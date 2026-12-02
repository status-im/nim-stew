# stew
# Copyright 2026 Status Research & Development GmbH
# Licensed under either of
#
#  * Apache License, version 2.0, ([LICENSE-APACHE](LICENSE-APACHE) or http://www.apache.org/licenses/LICENSE-2.0)
#  * MIT license ([LICENSE-MIT](LICENSE-MIT) or http://opensource.org/licenses/MIT)
#
# at your option. This file may not be copied, modified, or distributed except according to those terms.

{.used.}

import unittest2, ../stew/evalonce

suite "evalonce":
  test "evaluation counts":
    type
      Nested = object
        field: int
      Outer = object
        nested: Nested

    var calls = 0
    proc xxx(v: Outer): lent Nested =
      calls += 1
      v.nested
    var v = Outer(nested: Nested(field: 1))

    evalOnceAs(v.xxx.field, oncecall)
    evalOnceAs(v.nested.field, oncedirect)

    check:
      oncecall + oncecall + oncecall == 3
      oncedirect + oncedirect + oncedirect == 3
      addr(oncedirect) == addr(v.nested.field)
      addr(oncecall) != addr(v.nested.field)
      calls == 1
