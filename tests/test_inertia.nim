## The Inertia session bridge: flash, validation errors and history flags
## travel through helm, are rendered once, and are consumed by the next page.

import std/[syncio, assertions, strutils, json, result]
import std/http/httpmsg
import vessel
import stratus/http
import jot
import jot/dom
import helm
import ./harness

{.feature: "assumeSync".}

var g = newGraph()
let tags = newHttpTags()
let sessionStore = newMemoryStore()
let cfg = developmentSessionConfig()

let ia = withInertiaSessions(inertia(version = "v1", title = "App"))

proc setHandler(x: Exchange) {.passive.} =
  let s = sessionOf(x)
  s.flash("success", "Saved")
  s.putErrors(@[ErrorEntry(bag: "", field: "email", message: "required"),
                ErrorEntry(bag: "login", field: "password", message: "short")])
  s.markClearHistory()
  s.markEncryptHistory()
  s.markPreserveFragment()
  x.respond(redirect("/show"))

proc showHandler(x: Exchange) {.passive.} =
  x.respondPage(page("Home").put("count", 1))

let app = stratus(g)
  .around(withSessions(sessionStore, cfg))
  .around(inertiaMiddleware(ia))
  .mount("/", routes().post("/set", setHandler).get("/show", showHandler))

let sealed =
  case app.seal()
  of Ok(s): s
  of Err(e): raiseAssert("seal failed: " & $e)

proc mkReq(headers: seq[(string, string)]; path: string; meth = "GET"): Request =
  var hs = newSeq[Header]()
  var i = 0
  while i < headers.len:
    hs.add Header(name: headers[i][0], value: headers[i][1])
    inc i
  result = Request(meth: meth, methodTag: TagId(0'u32), path: path,
                   query: "", headers: hs, body: "", peer: "")

proc drive(headers: seq[(string, string)]; path: string;
           meth = "GET"): Exchange =
  let x = newExchange(mkReq(headers, path, meth), resolver(g).child(), tags)
  sealed.dispatch(x)
  result = x

block setFlashAndRedirect:
  let x = drive(@[("X-Inertia", "true"), ("X-Inertia-Version", "v1")],
                "/set", "POST")
  eqInt(x.pending.status, 303, "redirect after POST")
  let cookies = x.pending.headers.getAll("Set-Cookie")
  check(cookies.len > 0, "session cookie set")
  let semi = cookies[0].find(';')
  let cookie = if semi >= 0: cookies[0][0 ..< semi] else: cookies[0]
  check(cookie.startsWith("sid="), "session cookie name")

  let show = drive(@[("X-Inertia", "true"), ("X-Inertia-Version", "v1"),
                     ("Cookie", cookie)], "/show")
  eqInt(show.pending.status, 200, "show status")
  var doc = parseJson(show.pending.data)
  eqStr(doc{"flash"}{"success"}.getStr(), "Saved", "flash from session")
  eqStr(doc{"props"}{"errors"}{"email"}.getStr(), "required",
        "default error from session")
  eqStr(doc{"props"}{"errors"}{"login"}{"password"}.getStr(), "short",
        "named error from session")
  check(doc{"clearHistory"}.getBool(), "clearHistory from session")
  check(doc{"encryptHistory"}.getBool(), "encryptHistory from session")
  check(doc{"preserveFragment"}.getBool(), "preserveFragment from session")

  let again = drive(@[("X-Inertia", "true"), ("X-Inertia-Version", "v1"),
                      ("Cookie", cookie)], "/show")
  var empty = parseJson(again.pending.data)
  eqInt(empty{"flash"}.len, 0, "flash consumed once")
  eqInt(empty{"props"}{"errors"}.len, 0, "errors consumed once")
  check(not empty{"clearHistory"}.getBool(), "clearHistory consumed once")
  check(not empty{"encryptHistory"}.getBool(), "encryptHistory consumed once")
  check(not empty{"preserveFragment"}.getBool(), "preserveFragment consumed once")


block errorBagHeader:
  let setAgain = drive(@[("X-Inertia", "true"), ("X-Inertia-Version", "v1")],
                       "/set", "POST")
  let cookies2 = setAgain.pending.headers.getAll("Set-Cookie")
  check(cookies2.len > 0, "second session cookie")
  let semi2 = cookies2[0].find(';')
  let cookie2 = if semi2 >= 0: cookies2[0][0 ..< semi2] else: cookies2[0]
  let bagged = drive(@[("X-Inertia", "true"), ("X-Inertia-Version", "v1"),
                       ("X-Inertia-Error-Bag", "login"),
                       ("Cookie", cookie2)], "/show")
  var bagDoc = parseJson(bagged.pending.data)
  eqStr(bagDoc{"props"}{"errors"}{"login"}{"email"}.getStr(), "required",
        "default error nests under requested bag")
  eqStr(bagDoc{"props"}{"errors"}{"login"}{"password"}.getStr(), "short",
        "named error stays under the bag")
  check(kind(bagDoc{"props"}{"errors"}{"email"}) == JNull,
        "no flat default error under a bag")
finish()
