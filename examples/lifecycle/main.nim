## Session lifecycle primitives, without auth.
##
##   ./run.sh
##   curl -c /tmp/life.jar -b /tmp/life.jar -s localhost:18094/visit
##   curl -c /tmp/life.jar -b /tmp/life.jar -s localhost:18094/login
##   curl -c /tmp/life.jar -b /tmp/life.jar -s localhost:18094/whoami
##   curl -c /tmp/life.jar -b /tmp/life.jar -s localhost:18094/logout
##
## Compare the `sid` value before and after `/login`: regenerate rotates it.
## The auth package would call regenerate/destroy at these points; helm only
## exposes the primitives.

import std/[envvars, result, strutils, syncio]
import vessel
import stratus
import helm

{.feature: "assumeSync".}

let sessions = newMemoryStore()
let cfg = developmentSessionConfig()

proc visit(x: Exchange) {.passive.} =
  sessionOf(x).put("visit", "1")
  x.respond(text("visited"))

proc login(x: Exchange) {.passive.} =
  let s = sessionOf(x)
  s.regenerate()
  s.put("user", "ada")
  x.respond(text("logged in"))

proc whoami(x: Exchange) {.passive.} =
  x.respond(text("user=" & sessionOf(x).get("user")))

proc logout(x: Exchange) {.passive.} =
  sessionOf(x).destroy()
  x.respond(text("logged out"))

let app = stratus(newGraph())
  .around(withSessions(sessions, cfg))
  .mount("/", routes()
    .get("/visit", visit)
    .get("/login", login)
    .get("/whoami", whoami)
    .get("/logout", logout))

proc portFromEnv(): uint16 =
  let s = getEnv("STRATUS_PORT")
  if s.len == 0:
    return 18094'u16
  try:
    result = uint16(parseInt(s))
  except:
    result = 18094'u16

proc main() {.passive, raises.} =
  case validateSessionConfig(cfg)
  of Ok(_): discard
  of Err(e):
    echo "session config: ", e.detail
    quit 1
  run(app, defaultConfig(portFromEnv()))

try:
  main()
except:
  echo "server failed"