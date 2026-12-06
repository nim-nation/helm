## A session + CSRF example with SQLite.
##
##   cd helm/examples/app
##   cp .env.example .env   # opcional: puerto y ANCHOR_COOKIE_KEY
##   ./run.sh            # builds and runs on :8099
##
##   curl -c /tmp/jar -s localhost:8099/          # visits=1
##   curl -b /tmp/jar -s localhost:8099/          # visits=2
##   TOKEN=$(curl -b /tmp/jar -c /tmp/jar -s localhost:8099/csrf)
##   curl -b /tmp/jar -X POST \
##        -H "X-XSRF-TOKEN: $TOKEN" \
##        -H "Origin: http://localhost:8099" \
##        localhost:8099/reset
##
## The example uses the development cookie policy (no Secure) so it works on
## http://localhost. For a real deployment use productionSessionConfig() and
## csrfConfig(...) and serve over HTTPS.

import std/[syncio, times, result]
import vessel
import stratus
import siphon
import anchor
import helm
import breeze
import loam

{.feature: "assumeSync".}

proc loadOrExit(paths: seq[string]): Env =
  case loadEnv(paths)
  of Ok(e): result = e
  of Err(errors):
    for e in errors: echo "env: ", $e
    quit 1

proc valueOrExit[T](r: Result[T, EnvError]): T =
  case r
  of Ok(v): result = v
  of Err(e):
    echo "env: ", $e
    quit 1

let configEnv = loadOrExit(@[".env"])

proc devKeys(): CookieKeys =
  let configured = keysFromEnv()
  case validateKeys(configured)
  of Ok(_):
    result = configured
  of Err(_):
    echo "warning: ANCHOR_COOKIE_KEY is missing or invalid; using the " &
         "built-in development key"
    var raw: seq[byte] = @[]
    var i = 0
    while i < 32:
      raw.add byte(i + 1)
      inc i
    result = CookieKeys(current: raw, previous: @[])

proc home(x: Exchange) {.passive.} =
  let s = sessionOf(x)
  let n = s.getInt("visits", 0) + 1
  s.putInt("visits", n)
  x.respond(text("visits=" & $n))

proc reset(x: Exchange) {.passive.} =
  sessionOf(x).putInt("visits", 0)
  x.respond(text("reset"))

proc showToken(x: Exchange) {.passive.} =
  x.respond(text(csrfToken(x)))

proc health(x: Exchange) {.passive.} =
  x.respond(text("ok"))

# Built at module level: Nimony 0.6.5 mislowers a local App whose middleware
# seq captures values inside a passive proc.
var app = stratus(newGraph())
try:
  let db = openSessionsDb("sessions.db").unsafeGet()
  case migrateSessions(db)
  of Ok(_): discard
  of Err(e):
    echo "migrate failed: ", $e
    quit 1
  let sessions = sqliteSessionStore(db)
  let sessionCfg = developmentSessionConfig()
  case validateSessionConfig(sessionCfg)
  of Ok(_): discard
  of Err(e):
    echo "session config: ", e.detail
    quit 1
  let csrfCfg = developmentCsrfConfig(devKeys(),
    "http://localhost:" & $configEnv.getPort("STRATUS_PORT", 8099'u16).valueOrExit())
  case validateCsrfConfig(csrfCfg)
  of Ok(_): discard
  of Err(e):
    echo "csrf config: ", e.detail
    quit 1
  discard sessions.purge(toUnix(getTime()))
  app = stratus(newGraph())
    .around(withSessions(sessions, sessionCfg))
    .around(csrfMiddleware(csrfCfg))
    .mount("/", routes()
      .get("/", home)
      .get("/csrf", showToken)
      .get("/health", health)
      .post("/reset", reset))
except:
  echo "startup failed"
  quit 1

proc main() {.passive, raises.} =
  run(app, defaultConfig(configEnv.getPort("STRATUS_PORT", 8099'u16).valueOrExit()))

try:
  main()
except:
  echo "server failed"