## helm/inertia — sessions, flash and validation errors for the Inertia page.
##
## `stratus/http/inertia` stays unaware of sessions: it exposes three
## providers on the adapter. This module fills them from helm, so the page
## terminal keeps its single `x.respondPage(p)` shape and the kernel does not
## import helm.
##
## Contract: flash and errors are consumed once. A redirect stores them in the
## session; the page after the redirect renders them and clears them.

import std/[json, strutils]
import stratus/http
import jot
import jot/dom
import vessel
import helm/http
import helm/session

const
  KeyErrors = "inertia_errors"
  KeyClearHistory = "inertia_clear_history"
  KeyEncryptHistory = "inertia_encrypt_history"
  KeyPreserveFragment = "inertia_preserve_fragment"

proc errorsToJson(errors: seq[ErrorEntry]): string =
  var b = initJsonBuilder()
  b.arrayStart()
  var i = 0
  while i < errors.len:
    b.arrayStart()
    b.put(errors[i].bag)
    b.put(errors[i].field)
    b.put(errors[i].message)
    b.arrayEnd()
    inc i
  b.arrayEnd()
  result = $b.finish()

proc errorsFromJson(raw: string): seq[ErrorEntry] =
  result = @[]
  if raw.len == 0:
    return
  var tree: JsonTree
  try:
    tree = parseJson(raw)
  except:
    return
  let root = tree.root
  if root.kind != JArray:
    return
  for item in items(root):
    if item.kind == JArray and item.len >= 3:
      result.add ErrorEntry(bag: elem(item, 0).getStr(),
                            field: elem(item, 1).getStr(),
                            message: elem(item, 2).getStr())

proc putErrors*(s: Session; errors: seq[ErrorEntry]) =
  ## Store validation errors for the next page. Call it before a redirect;
  ## the next page renders them as props.errors and clears them.
  s.put(KeyErrors, errorsToJson(errors))

proc flashErrors*(s: Session; errors: seq[ErrorEntry]) =
  ## Alias that reads better from a form handler.
  s.putErrors(errors)

proc markClearHistory*(s: Session) =
  s.put(KeyClearHistory, "1")

proc markEncryptHistory*(s: Session) =
  s.put(KeyEncryptHistory, "1")

proc markPreserveFragment*(s: Session) =
  s.put(KeyPreserveFragment, "1")

proc withInertiaSessions*(ia: Inertia): Inertia =
  ## Fill the adapter's flash, error and history providers from helm.
  ## Mount the session middleware first so the providers see the session.
  ia.flashProvider = proc (x: Exchange; b: JsonBuilder) {.closure.} =
    let entries = takeFlashAll(sessionOf(x))
    var i = 0
    while i < entries.len:
      b.field(entries[i][0]):
        b.put(entries[i][1])
      inc i

  ia.errorsProvider = proc (x: Exchange): seq[ErrorEntry] {.closure.} =
    let raw = take(sessionOf(x), KeyErrors)
    result = errorsFromJson(raw)

  ia.historyProvider = proc (x: Exchange; p: Page) {.closure.} =
    let s = sessionOf(x)
    if take(s, KeyClearHistory) == "1":
      p.clearHistory = true
    if take(s, KeyEncryptHistory) == "1":
      p.encryptHistory = true
    if take(s, KeyPreserveFragment) == "1":
      p.preserveFragment = true

  result = ia