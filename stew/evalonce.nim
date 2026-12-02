# stew
# Copyright 2024 Status Research & Development GmbH
# Licensed under either of
#
#  * Apache License, version 2.0, ([LICENSE-APACHE](LICENSE-APACHE) or http://www.apache.org/licenses/LICENSE-2.0)
#  * MIT license ([LICENSE-MIT](LICENSE-MIT) or http://opensource.org/licenses/MIT)
#
# at your option. This file may not be copied, modified, or distributed except according to those terms.

import std/macros

proc isTrivialExpr(node: NimNode): bool =
  ## True if `node` is an expression that can be evaluated multiple times
  ## without side effects or meaningful cost, so it can be used directly
  ## instead of being stored in a temporary variable.
  ##
  ## Such expressions contain no call: they are limited to constant
  ## literals, variable/constant references, field accesses, casts,
  ## dereferences, `addr` and type expressions.
  case node.kind
  of nnkSym, nnkIdent, nnkType, nnkTypeOfExpr, nnkBind, nnkLiterals:
    true
  of nnkDotExpr, nnkCheckedFieldExpr, nnkDerefExpr,
     nnkCast, nnkAddr, nnkObjDownConv:
    # Pure only if every sub-expression is trivial; the field/type names
    # are identifiers which are trivially so.
    for child in node:
      if not isTrivialExpr(child):
        return false
    true
  of nnkBracketExpr:
    # `p[]` (a dereference, a single child) is trivial, but `a[i]` (an
    # index access, two children) is a call.
    node.len == 1 and isTrivialExpr(node[0])
  of nnkCommand:
    # `addr x` is trivial, but any other command may have side effects.
    node.len == 2 and $node[0] == "addr" and isTrivialExpr(node[1])
  else:
    false

macro evalOnceAs*(exp: typed, alias: untyped{nkIdent}): untyped =
  ## Ensure that `exp` is evaluated only once unless it is a trivial
  ## expression in which case it's used directly.
  ##
  ## A trivial expression is one that can be evaluated multiple times
  ## without side effects or meaningful cost: a constant, a variable
  ## reference, a field access, a cast, a dereference, `addr` or a type
  ## expression. Anything else (a call, an operator, an index access, ...)
  ## is stored in a temporary variable so it is evaluated only once.
  ##
  ## A common case where this is useful is template parameters which, when
  ## an expression is passed in, get evaluated multiple times.
  ##
  ## Based on a similar macro in std/sequtils
  let
    body = nnkStmtList.newTree()
    val =
      if isTrivialExpr(exp):
        # The expression is trivial, so it can be used directly
        exp
      else:
        let val = genSym(ident = "evalOnce_" & $alias)
        body.add newLetStmt(val, exp)
        val
  body.add(
    newProc(
      name = genSym(nskTemplate, $alias),
      params = [getType(untyped)],
      body = val,
      procType = nnkTemplateDef,
    )
  )

  body
