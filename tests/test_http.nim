import std/[assertions, options, result, strutils, syncio, times]
import std/http/httpmsg
import vessel
import stratus/http
import helm
import ./harness

proc exchange(meth: string; headers: seq[Header] = @[]): Exchange =
  let req = Request(meth: meth, methodTag: TagId(0'u32), path: "/",
                    query: "", headers: headers, body: "",
                    peer: "127.0.0.1")
  result = newExchange(req, resolver(newGraph()), newHttpTags())

proc cookieToken(x: Exchange; name: string): string =
  let raw = x.pending.headers.get("Set-Cookie")
  let prefix = name & "="
  if not raw.startsWith(prefix):
    return ""
  let start = prefix.len
  var stop = raw.find(';')
  if stop < 0:
    stop = raw.len
  result = raw[start ..< stop]

var cfg = developmentSessionConfig()
cfg.cookie.name = "sid"
cfg.hashIds = true

let sessions = newMemoryStore()
let mw = withSessions(sessions, cfg)

# 1. A handler that touches the session creates a row and a cookie.
proc first(x: Exchange) {.passive, closure.} =
  let s = sessionOf(x)
  s.putInt("n", 1)
  x.respond(text("1"))

let x1 = exchange("GET")
mw(first)(x1)
eqInt(x1.pending.status, 200, "first status")
check(x1.pending.headers.get("Vary").contains("Cookie"), "first request varies on Cookie")
let sid = cookieToken(x1, "sid")
check(sid.len > 0, "first request sets sid")
let key1 = storeKey(cfg, sid)
case sessions.get(key1)
of Ok(_): discard
of Err(e): raiseAssert("first row missing: " & e.detail)

# 1b. An existing Vary is preserved.
let xv = exchange("GET")
mw(proc (x: Exchange) {.passive, closure.} =
  x.pending.headers.setHeader("Vary", "Accept-Encoding")
  x.respond(text("ok")))(xv)
eqStr(xv.pending.headers.get("Vary"), "Accept-Encoding, Cookie",
      "existing Vary preserved")

# 2. The second request loads it and sees the value.
proc readN(x: Exchange) {.passive, closure.} =
  let s = sessionOf(x)
  x.respond(text($s.getInt("n", -1)))

let x2 = exchange("GET", @[Header(name: "Cookie", value: "sid=" & sid)])
mw(readN)(x2)
eqStr(x2.pending.data, "1", "second request reads n")

# 2b. Flash survives the roundtrip and is consumed once.
proc setFlash(x: Exchange) {.passive, closure.} =
  sessionOf(x).flash("notice", "saved")
  x.respond(text("ok"))

let xf = exchange("GET", @[Header(name: "Cookie", value: "sid=" & sid)])
mw(setFlash)(xf)

proc readFlash(x: Exchange) {.passive, closure.} =
  x.respond(text(sessionOf(x).takeFlash("notice")))

let xf1 = exchange("GET", @[Header(name: "Cookie", value: "sid=" & sid)])
mw(readFlash)(xf1)
eqStr(xf1.pending.data, "saved", "flash read after save")
let xf2 = exchange("GET", @[Header(name: "Cookie", value: "sid=" & sid)])
mw(readFlash)(xf2)
eqStr(xf2.pending.data, "", "flash consumed once")

# 3. A handler that does not touch the session sends no new cookie.
proc untouched(x: Exchange) {.passive, closure.} =
  discard sessionOf(x)
  x.respond(text("ok"))

let x3 = exchange("GET", @[Header(name: "Cookie", value: "sid=" & sid)])
mw(untouched)(x3)
eqInt(x3.pending.headers.getAll("Set-Cookie").len, 0, "untouched sends no cookie")

# 4. A handler that never asks for a session creates no row at all.
let fresh = newMemoryStore()
let freshMw = withSessions(fresh, cfg)
proc noSession(x: Exchange) {.passive, closure.} =
  x.respond(text("ok"))
let x4 = exchange("GET")
freshMw(noSession)(x4)
eqInt(x4.pending.headers.getAll("Set-Cookie").len, 0, "no session no cookie")

# 5. Regenerate deletes the old row and issues a new cookie.
proc rotate(x: Exchange) {.passive, closure.} =
  let s = sessionOf(x)
  s.regenerate()
  s.put("marker", "yes")
  x.respond(text("ok"))

let x5 = exchange("GET", @[Header(name: "Cookie", value: "sid=" & sid)])
mw(rotate)(x5)
let sid2 = cookieToken(x5, "sid")
check(sid2.len > 0 and sid2 != sid, "regenerate issues a new id")
case sessions.get(storeKey(cfg, sid))
of Ok(_): raiseAssert("old row still present")
of Err(e): eqInt(ord(e.kind), ord(seNotFound), "old row deleted")

# 6. Destroy deletes the row and expires the cookie.
proc logout(x: Exchange) {.passive, closure.} =
  sessionOf(x).destroy()
  x.respond(text("bye"))

let x6 = exchange("GET", @[Header(name: "Cookie", value: "sid=" & sid2)])
mw(logout)(x6)
check(cookieToken(x6, "sid").len == 0, "destroy clears the cookie value")
check(x6.pending.headers.get("Set-Cookie").contains("Max-Age=-1"), "destroy expires")
case sessions.get(storeKey(cfg, sid2))
of Ok(_): raiseAssert("destroyed row still present")
of Err(e): eqInt(ord(e.kind), ord(seNotFound), "destroy deleted the row")

# 6b. A stale cookie (no row) is expired on an untouched request.
let x6b = exchange("GET", @[Header(name: "Cookie", value: "sid=missing")])
mw(noSession)(x6b)
check(x6b.pending.headers.get("Set-Cookie").contains("Max-Age=-1"), "stale cookie expired")

# 7. A detached session is inert.
let outside = exchange("GET")
let detached = sessionOf(outside)
eqBool(detached.attached(), false, "no middleware is detached")
detached.put("x", "1")
eqStr(detached.get("x"), "", "detached write is a no-op")

# 8. A store failure is a 500 before the handler runs.
let broken = SessionStore(
  get: proc (key: string): Result[SessionRecord, StoreError] {.closure.} =
    err[SessionRecord, StoreError](
      storeError(seUnavailable, "down")),
  save: proc (r: SessionRecord): Result[bool, StoreError] {.closure.} =
    err[bool, StoreError](storeError(seUnavailable, "down")),
  destroy: proc (key: string): Result[bool, StoreError] {.closure.} =
    err[bool, StoreError](storeError(seUnavailable, "down")),
  purge: proc (now: int64): Result[int, StoreError] {.closure.} =
    err[int, StoreError](storeError(seUnavailable, "down")))
let brokenMw = withSessions(broken, cfg)
let x7 = exchange("GET", @[Header(name: "Cookie", value: "sid=whatever")])
brokenMw(noSession)(x7)
eqInt(x7.pending.status, 500, "store failure is 500")

finish()