## Copyright (c) 2018-2025 Status Research & Development GmbH
## Licensed under either of
##  * Apache License, version 2.0, ([LICENSE-APACHE](LICENSE-APACHE))
##  * MIT license ([LICENSE-MIT](LICENSE-MIT))
## at your option.
## This file may not be copied, modified, or distributed except according to
## those terms.

## This module implements Base58 encoding and decoding procedures.
## This module supports three variants of Base58 (Bitcoin, XRP Ledger, Flickr).

import std/[algorithm, volatile]
import pkg/results

type
  Base58Status* {.pure.} = enum
    Error,
    Success,
    Incorrect,
    Overrun

  Base58Alphabet* = object
    decode*: array[128, int8]
    encode*: array[58, uint8]

  BTCBase58* = object
    ## Type to use Bitcoin alphabet
  XRPBase58* = object
    ## Type to use XRP Ledger alphabet
  FLCBase58* = object
    ## Type to use Flickr alphabet
  Base58* = BTCBase58
    ## By default we are using Bitcoin alphabet
  Base58C* = BTCBase58 | XRPBase58 | FLCBase58
    ## Supported types

  Base58Error* = object of CatchableError
    ## Base58 specific exception type

func newAlphabet58*(s: string): Base58Alphabet =
  doAssert(len(s) == 58)
  for i in 0..<len(s):
    result.encode[i] = cast[uint8](s[i])
  for i in 0..<len(result.decode):
    result.decode[i] = -1
  for i in 0..<len(result.encode):
    result.decode[int(result.encode[i])] = int8(i)

const
  BTCAlphabet* = newAlphabet58("123456789ABCDEFGHJKLMNPQRSTUV" &
                               "WXYZabcdefghijkmnopqrstuvwxyz")
  XRPAlphabet* = newAlphabet58("rpshnaf39wBUDNEGHJKLM4PQRST7V" &
                               "WXYZ2bcdeCg65jkm8oFqi1tuvAxyz")
  FlickrAlphabet* = newAlphabet58("123456789abcdefghijkmnopqrstu" &
                                  "vwxyzABCDEFGHJKLMNPQRSTUVWXYZ")

func encodedLength*(btype: typedesc[Base58C], length: int): int =
  ## Return estimated length of Base58 encoded value for plain length
  ## ``length``.
  result = (length * 138) div 100 + 1

func decodedLength*(btype: typedesc[Base58C], length: int): int =
  ## Return estimated length of decoded value of Base58 encoded value of length
  ## ``length``.
  result = length + 4

func mulAdd(num: var openArray[byte|char], size: int,
            factor, summand: uint, base: static uint): Opt[int] =
  ## Multiply ``num[0 ..< size]`` by ``factor`` and add ``summand``. The number
  ## has one digit of ``base`` per item, the least significant one first, and
  ## grows as needed. Returns its new size, or ``none`` if ``num`` is too short.
  static: doAssert base <= uint8.high.uint + 1
  var
    size = if factor != 0: size else: 0
    carry = summand
  for i in 0 ..< size:
    carry += uint(num[i]) * factor
    num[i] = cast[typeof(num[i])](carry mod base)
    carry = carry div base
  while carry > 0:
    if size > high(num):
      return Opt.none(int)
    num[size] = cast[typeof(num[size])](carry mod base)
    carry = carry div base
    inc(size)
  Opt.some(size)

func encode*(btype: typedesc[Base58C], inbytes: openArray[byte],
             outstr: var openArray[char], outlen: var int): Base58Status =
  ## Encode array of bytes ``inbytes`` using Base58 encoding and store
  ## result to ``outstr``. On success ``Base58Status.Success`` will be returned
  ## and ``outlen`` will be set to number of characters stored inside of
  ## ``outstr``. If length of ``outstr`` is not enough then
  ## ``Base58Status.Overrun`` will be returned and ``outlen`` will be set to
  ## upper bound of number of characters required.
  ##
  ## ``outstr`` must not overlap with ``inbytes``.
  when btype is BTCBase58:
    const alphabet = BTCAlphabet
  elif btype is XRPBase58:
    const alphabet = XRPAlphabet
  elif btype is FLCBase58:
    const alphabet = FlickrAlphabet

  let binsz = len(inbytes)
  var zcount = 0

  while zcount < binsz and inbytes[zcount] == 0x00'u8:
    inc(zcount)

  outlen = zcount
  if zcount < binsz:
    outlen += btype.encodedLength(binsz - zcount)
  if zcount > len(outstr):
    return Base58Status.Overrun

  var
    size = 0
    i = zcount
  while i < binsz:
    var value = 0'u
    const maxBytes = sizeof(uint) - 1  # 58 * 256^n fits in uint
    let count = min(maxBytes, binsz - i)
    for _ in 0 ..< count:
      value = (value shl 8) or uint(inbytes[i])
      inc(i)
    size = outstr.toOpenArray(zcount, high(outstr))
        .mulAdd(size, 1'u shl (8 * count), value, base = 58).valueOr:
      for c in outstr.mitems:
        volatileStore(addr c, '\0')
      return Base58Status.Overrun
  outlen = zcount + size

  for k in 0 ..< zcount:
    outstr[k] = cast[char](alphabet.encode[0])
  outstr.toOpenArray(zcount, outlen - 1).reverse()
  for k in zcount ..< outlen:
    outstr[k] = cast[char](alphabet.encode[ord(outstr[k])])
  Base58Status.Success

func encode*(btype: typedesc[Base58C],
             inbytes: openArray[byte]): string {.inline.} =
  ## Encode array of bytes ``inbytes`` using Base58 encoding and return
  ## encoded string.
  var size = (len(inbytes) * 138) div 100 + 1
  result = newString(size)
  if btype.encode(inbytes, result.toOpenArray(0, size - 1),
                  size) == Base58Status.Success:
    result.setLen(size)
  else:
    result = ""

func decode*[T: byte|char](btype: typedesc[Base58C], instr: openArray[T],
             outbytes: var openArray[byte], outlen: var int): Base58Status =
  ## Decode Base58 string and store array of bytes to ``outbytes``. On success
  ## ``Base58Status.Success`` will be returned and ``outlen`` will be set
  ## to number of bytes stored.
  ##
  ## Length of ``outbytes`` must be equal or more then ``len(instr) + 4``.
  ##
  ## ``outbytes`` must not overlap with ``instr``.
  ##
  ## If ``instr`` has characters which are not part of Base58 alphabet, then
  ## ``Base58Status.Incorrect`` will be returned and ``outlen`` will be set to
  ## ``0``.
  ##
  ## If length of ``outbytes`` is not enough to store decoded bytes, then
  ## ``Base58Status.Overrun`` will be returned and ``outlen`` will be set to
  ## number of bytes required.
  when btype is BTCBase58:
    const alphabet = BTCAlphabet
  elif btype is XRPBase58:
    const alphabet = XRPAlphabet
  elif btype is FLCBase58:
    const alphabet = FlickrAlphabet

  if len(instr) == 0:
    outlen = 0
    return Base58Status.Success

  if len(outbytes) < len(instr) + 4:
    outlen = len(instr) + 4
    return Base58Status.Overrun

  for c in instr:
    if byte(c) >= 0x80'u8 or alphabet.decode[byte(c)] < 0:
      outlen = 0
      return Base58Status.Incorrect

  var zcount = 0
  while zcount < len(instr) and byte(instr[zcount]) == alphabet.encode[0]:
    outbytes[zcount] = 0x00'u8
    inc(zcount)

  var
    size = 0
    i = zcount
  while i < len(instr):
    var
      factor = 1'u
      value = 0'u
    # 256 * 58^n fits in uint, as 58 < 2^6
    const maxChars = (sizeof(uint) - 1) * 8 div 6
    let count = min(maxChars, len(instr) - i)
    for _ in 0 ..< count:
      factor *= 58
      value = value * 58 + uint(alphabet.decode[byte(instr[i])])
      inc(i)
    size = outbytes.toOpenArray(zcount, high(outbytes))
      .mulAdd(size, factor, value, 256).expect("outbytes is longer than instr")
  outlen = zcount + size

  outbytes.toOpenArray(zcount, outlen - 1).reverse()
  Base58Status.Success

func decode*(btype: typedesc[Base58C], instr: string): seq[byte] =
  ## Decode Base58 string ``instr`` and return sequence of bytes as result.
  if len(instr) > 0:
    var size = len(instr) + 4
    result = newSeq[byte](size)
    if btype.decode(instr, result, size) == Base58Status.Success:
      result.setLen(size)
    else:
      raise newException(Base58Error, "Incorrect base58 string")
