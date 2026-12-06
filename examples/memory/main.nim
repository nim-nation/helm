## Server-side sessions with the in-memory store.
##
##   ./run.sh
##   curl -c /tmp/mem.jar -b /tmp/mem.jar -s localhost:18092/
##   curl -c /tmp/mem.jar -b /tmp/mem.jar -s localhost:18092/
##   curl -c /tmp/mem.jar -b /tmp/mem.jar -s localhost:18092/reset

import std/[envvars, result, strutils, syncio]
import vessel
import stratus
import helm

{.feature: "assumeSync".}

let sessions = newMemoryStore(maxEntries = 1_000)
let cfg = developmentSessionConfig()

proc visits(x: Exchange) {.passive.} =
  let s = sessionOf(x)
  let n = s.getInt("visits", 0) + 1
  s.putInt("visits", n)
  x.respond(text("visits=" & $n))

proc reset(x: Exchange) {.passive.} =
  sessionOf(x).putInt("visits", 0)
  x.respond(text("reset"))

let app = stratus(newGraph())
  .around(withSessions(sessions, cfg))
  .mount("/", routes()
    .get("/", visits)
    .get("/reset", reset))

proc portFromEnv(): uint16 =
  let s = getEnv("STRATUS_PORT")
  if s.len == 0:
    return 18092'u16
  try:
    result = uint16(parseInt(s))
  except:
    result = 18092'u16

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