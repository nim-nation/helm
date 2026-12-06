## Flash is one-shot: set it, redirect, read it once.
##
##   ./run.sh
##   curl -c /tmp/flash.jar -b /tmp/flash.jar -L -s localhost:18093/
##   curl -c /tmp/flash.jar -b /tmp/flash.jar -s localhost:18093/next

import std/[envvars, result, strutils, syncio]
import vessel
import stratus
import helm

{.feature: "assumeSync".}

let sessions = newMemoryStore()
let cfg = developmentSessionConfig()

proc start(x: Exchange) {.passive.} =
  sessionOf(x).flash("notice", "saved")
  x.respond(redirect("/next"))

proc next(x: Exchange) {.passive.} =
  x.respond(text(sessionOf(x).takeFlash("notice")))

let app = stratus(newGraph())
  .around(withSessions(sessions, cfg))
  .mount("/", routes()
    .get("/", start)
    .get("/next", next))

proc portFromEnv(): uint16 =
  let s = getEnv("STRATUS_PORT")
  if s.len == 0:
    return 18093'u16
  try:
    result = uint16(parseInt(s))
  except:
    result = 18093'u16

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