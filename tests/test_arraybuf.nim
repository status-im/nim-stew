# stew
# Copyright 2024 Status Research & Development GmbH
# Licensed under either of
#
#  * Apache License, version 2.0, ([LICENSE-APACHE](LICENSE-APACHE) or http://www.apache.org/licenses/LICENSE-2.0)
#  * MIT license ([LICENSE-MIT](LICENSE-MIT) or http://opensource.org/licenses/MIT)
#
# at your option. This file may not be copied, modified, or distributed except according to those terms.

{.used.}

import
  ../stew/arraybuf,
  unittest2

suite "ArrayBuf":
  test "single evaluation":
    var v: byte = 0
    proc f(): ArrayBuf[33, byte] =
      v += 1
      result.add v

    # check doesn't support `openArray` (!)
    doAssert f().data() == [byte 1]

  test "single evaluation (trivial expressions used directly)":
    # A field access is a trivial expression, so it's used directly
    # instead of being stored in a temporary variable.
    type Holder = object
      buf: ArrayBuf[4, byte]

    var h = Holder()
    h.buf.add(byte 1)
    h.buf.add(byte 2)
    doAssert h.buf.data() == [byte 1, 2]

    # A call is not trivial, so it's evaluated exactly once even when
    # nested under a trivial field access.
    var v: byte = 0
    proc f(): Holder =
      inc v
      result.buf.add(v)
    doAssert f().buf.data() == [byte 1]
    doAssert v == 1

  test "data() on a field access does not leak a copy symbol":
    # Regression test for the symbol leak described in `arraybuf.nim`:
    # when `data` was a template, `evalOnceAs` leaked a
    # `let evalOnce_bArrayBufPrivate = <arg>` copy (and a template
    # definition) into the caller's scope for non-symbol arguments. The
    # `var openArray` result then pointed at the leaked let copy, and
    # assigning through it failed to compile with "cannot be assigned to".
    # See also https://github.com/nim-lang/Nim/issues/24260
    type Holder = object
      buf: ArrayBuf[4, byte]

    var h = Holder()
    h.buf.add(byte 1)
    h.buf.add(byte 2)

    h.buf.data()[0] = 99
    doAssert h.buf.data() == [byte 99, 2]

  test "data() on empty buffer":
    # Regression test: `data` used to compute the end index as `b.n - 1`,
    # which underflows for an empty buffer (e.g. `uint8` -> 255).
    var v: ArrayBuf[4, byte]
    doAssert v.data() == []
    doAssert v.data().len == 0 # `var` overload

  test "overflow add":
    var v: ArrayBuf[2, byte]
    v.add(byte 0)
    doAssert v.data() == [byte 0]

    v.add([byte 1, 2, 3])

    doAssert v.data() == [byte 0, 1]

    v.add(byte 4)
    doAssert v.data() == [byte 0, 1]

  test "setLen clearing":
    var v: ArrayBuf[5, byte]

    v.add(1)
    v.add(2)

    check: v.pop() == 2

    v.setLen(2)
    check:
      v[^1] == 0 # not 2!


    v[1] = 42

    v.setLen(1)
    check:
      v[0] == 1
      v.len == 1
    v.setLen(2)
    doAssert v.data() == [byte 1, 0]

  test "construction":
    let
      a0 = ArrayBuf[4, byte].initCopyFrom([])
      a2 = ArrayBuf[2, byte].initCopyFrom([byte 2, 3, 4, 5])
      a3 = ArrayBuf[5, byte].initCopyFrom([byte 2, 3, 4])
      a5 = ArrayBuf[5, byte].initCopyFrom([byte 2, 3])

    check:
      a0.len == 0
      a2.data() == [byte 2, 3]
      a3.data() == [byte 2, 3, 4]
      a5.data() == [byte 2, 3]

  test "mitems":
    var v: ArrayBuf[3, int]
    v.add(10)
    v.add(20)
    v.add(30)
    for x in mitems(v):
      x *= 2
    doAssert v.data() == [int 20, 40, 60]

  test "del (O(1))":
    var v: ArrayBuf[5, int]
    v.add([10, 11, 12, 13, 14])
    v.del(2)
    doAssert v.data() == [int 10, 11, 14, 13] and v.len == 4

    # deleting the last item is a no-op move
    v.del(v.len - 1)
    doAssert v.data() == [int 10, 11, 14]

  test "delete (O(n), preserves order)":
    var v: ArrayBuf[5, int]
    v.add([1, 2, 3, 4, 5])
    v.delete(2)
    doAssert v.data() == [int 1, 2, 4, 5] and v.len == 4

    v.delete(0) # first
    doAssert v.data() == [int 2, 4, 5]

    v.delete(v.len - 1) # last
    doAssert v.data() == [int 2, 4]

  test "insert":
    var v: ArrayBuf[5, int]
    v.add([1, 3, 5])
    v.insert(99, 0)
    doAssert v.data() == [int 99, 1, 3, 5]
    v.insert(2, 1)
    doAssert v.data() == [int 99, 2, 1, 3, 5] and v.len == 5

    # inserting into a full buffer drops the last item to make room
    v.insert(42, 0)
    doAssert v.data() == [int 42, 99, 2, 1, 3] and v.len == 5

  test "insert default index":
    var v: ArrayBuf[3, int]
    v.add([2, 3])
    v.insert(1) # `i` defaults to 0
    doAssert v.data() == [int 1, 2, 3]

  test "find":
    let v = ArrayBuf[4, int].initCopyFrom([int 10, 20, 30, 40])
    doAssert v.find(30) == 2 and v.find(10) == 0 and v.find(99) == -1

  test "contains / in":
    let v = ArrayBuf[4, int].initCopyFrom([int 10, 20, 30, 40])
    doAssert v.contains(30) and not v.contains(99)
    doAssert 20 in v and 99 notin v

  test "at":
    let v = ArrayBuf[4, int].initCopyFrom([int 10, 20])
    doAssert @v == @[10, 20]

