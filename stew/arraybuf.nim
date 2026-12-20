# stew
# Copyright 2024 Status Research & Development GmbH
# Licensed under either of
#
#  * Apache License, version 2.0, ([LICENSE-APACHE](LICENSE-APACHE) or http://www.apache.org/licenses/LICENSE-2.0)
#  * MIT license ([LICENSE-MIT](LICENSE-MIT) or http://opensource.org/licenses/MIT)
#
# at your option. This file may not be copied, modified, or distributed except according to those terms.

import std/macros, ./[evalonce, arrayops]

type ArrayBuf*[N: static int, T] = object
  ## An fixed-capacity, allocation-free buffer with a seq-like API - suitable
  ## for keeping small amounts of data since the full capacity is reserved on
  ## instantiation (using an `array`).
  #
  # `N` must be "simple enough" or one of these will trigger
  # TODO https://github.com/nim-lang/Nim/issues/24043
  # TODO https://github.com/nim-lang/Nim/issues/24044
  # TODO https://github.com/nim-lang/Nim/issues/24045
  buf*: array[N, T]

  when sizeof(int) > sizeof(uint8):
    when N <= int(uint8.high):
      n*: uint8
    else:
      when sizeof(int) > sizeof(uint16):
        when N <= int(uint16.high):
          n*: uint16
        else:
          when sizeof(int) > sizeof(uint32):
            # TODO https://github.com/nim-lang/Nim/issues/24041
            when N <= cast[int](uint32.high):
              n*: uint32
            else:
              n*: int
          else:
            n*: int
      else:
        n*: int
  else:
    n*: int
      # Number of entries actually in use - uses the smallest unsigned integer
      # that can hold values up to the capacity to avoid wasting memory on
      # alignment and counting, specially when `T = byte` and odd sizes are used

template len*(b: ArrayBuf): int =
  int(b.n)

template setLen*(b: var ArrayBuf, newLenParam: int) =
  block:
    let newLen = newLenParam
    for i in newLen ..< b.len():
      reset(b.buf[i]) # reset cleared items when shrinking
    b.n = cast[typeof(b.n)](newLen)

macro data*(bParam: ArrayBuf): openArray =
  # TODO https://github.com/nim-lang/Nim/issues/24260
  # `evalOnceAs` in a template leaks symbols so we need to use a macro instead.
  # see also https://github.com/nim-lang/Nim/issues/24261 - a block is not
  # apprpriate because `bParam` needs to live in the caller scope.
  let b = ident repr genSym(nskTemplate, "b")
  quote:
    `bParam`.evalOnceAs(`b`)
    `b`.buf.toOpenArray(0, `b`.len() - 1)

macro data*(bParam: var ArrayBuf): var openArray =
  # TODO https://github.com/nim-lang/Nim/issues/24260
  # `evalOnceAs` in a template leaks symbols so we need to use a macro instead.
  # see also https://github.com/nim-lang/Nim/issues/24261 - a block is not
  # apprpriate because `bParam` needs to live in the caller scope.
  let b = ident repr genSym(nskTemplate, "b")
  quote:
    `bParam`.evalOnceAs(`b`)
    `b`.buf.toOpenArray(0, `b`.len() - 1)

iterator items*[N, T](b: ArrayBuf[N, T]): lent T =
  for i in 0 ..< b.len:
    yield b.buf[i]

iterator mitems*[N, T](b: var ArrayBuf[N, T]): var T =
  for i in 0 ..< b.len:
    yield b.buf[i]

iterator pairs*[N, T](b: ArrayBuf[N, T]): (int, lent T) =
  for i in 0 ..< b.len:
    yield (i, b.buf[i])

template `[]`*[N, T](b: ArrayBuf[N, T], i: int): lent T =
  b.buf[i]

template `[]`*[N, T](b: var ArrayBuf[N, T], i: int): var T =
  b.buf[i]

template `[]=`*[N, T](b: var ArrayBuf[N, T], i: int, v: T) =
  b.buf[i] = v

template `[]`*[N, T](b: ArrayBuf[N, T], i: BackwardsIndex): lent T =
  b.buf[b.len - int(i)]

template `==`*(a, b: ArrayBuf): bool =
  a.data() == b.data()

template `<`*(a, b: ArrayBuf): bool =
  a.data() < b.data()

template initCopyFrom*[N, T](
    _: type ArrayBuf[N, T], data: openArray[T]
): ArrayBuf[N, T] =
  var v: ArrayBuf[N, T]
  v.n = typeof(v.n)(v.buf.copyFrom(data))
  v

template initCopyFrom*[N, T](
    _: type ArrayBuf[N, T], data: array[N, T]
): ArrayBuf[N, T] =
  # Shortcut version that avoids zeroMem on matching lengths
  ArrayBuf[N, T](buf: data, n: N)

template add*[N, T](b: var ArrayBuf[N, T], v: T) =
  ## Adds items up to capacity then drops the rest
  # TODO `b` is evaluated multiple times but since it's a `var` this should
  #      _hopefully_ be fine..
  if b.len < N:
    b.buf[b.len] = v
    b.n += 1

template add*[N, T](b: var ArrayBuf[N, T], v: openArray[T]) =
  ## Adds items up to capacity then drops the rest
  # TODO `b` is evaluated multiple times but since it's a `var` this should
  #      _hopefully_ be fine..
  b.n += typeof(b.n)(b.buf.toOpenArray(b.len, N - 1).copyFrom(v))

template pop*[N, T](b: var ArrayBuf[N, T]): T =
  ## Return the last item while removing it from the buffer
  # TODO `b` is evaluated multiple times but since it's a `var` this should
  #      _hopefully_ be fine..
  assert b.n > 0, "pop from empty ArrayBuf"
  b.n -= 1
  move(b.buf[b.n])

template del*[N, T](b: var ArrayBuf[N, T], i: int) =
  ## Deletes the item at index `i` by putting `b[^1]` into position `i`.
  ##
  ## This is an `O(1)` operation (does not preserve order).
  ## See also: `delete` for the `O(n)` order-preserving version.
  let last = b.len - 1
  if i != last:
    b.buf[i] = move(b.buf[last])
  b.setLen(last)

template delete*[N, T](b: var ArrayBuf[N, T], i: int) =
  ## Deletes the item at index `i` by moving all `b[i+1..^1]` items one
  ## position to the left.
  ##
  ## This is an `O(n)` operation (preserves order).
  ## See also: `del` for the `O(1)` version.
  let last = b.len - 1
  for j in i ..< last:
    b.buf[j] = move(b.buf[j + 1])
  b.setLen(last)

template insert*[N, T](b: var ArrayBuf[N, T], item: T, i = 0) =
  ## Inserts `item` into `b` at position `i`, shifting later items one
  ## position to the right.
  ##
  ## When the buffer is already full the last item is dropped to make room,
  ## matching the "add up to capacity then drop the rest" behaviour of `add`.
  if b.len < N:
    for j in countdown(b.len - 1, i):
      b.buf[j + 1] = move(b.buf[j])
    b.buf[i] = item
    b.n += 1
  else:
    for j in countdown(N - 1, i + 1):
      b.buf[j] = move(b.buf[j - 1])
    b.buf[i] = item

template find*[N, T](b: ArrayBuf[N, T], item: T): int =
  ## Returns the first index of `item` in `b` or -1 if not found.
  var pos = -1
  for i, x in pairs(b):
    if x == item:
      pos = i
      break
  pos

template contains*[N, T](b: ArrayBuf[N, T], item: T): bool =
  ## Returns true if `item` is in `b` or false if not found. This is a
  ## shortcut for `find(b, item) >= 0`.
  ##
  ## This allows the `in` operator: `item in b`.
  b.find(item) >= 0

template `@`*[N, T](b: ArrayBuf[N, T]): seq[T] =
  @(b.data())
