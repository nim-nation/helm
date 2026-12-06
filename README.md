# helm

Sesiones server-side para Nimony. `helm` define el contrato `SessionStore`,
trae un store en memoria con lock y el middleware de Stratus. El adapter
SQLite vive en `breeze` para que `helm` no conozca SQL.

Es un paquete aparte que depende de `anchor` (cookie) y `stratus` (HTTP). No
sabe qué es un usuario, un rol o un password: eso es el paquete de auth.

## Quick start

```nim
import vessel
import stratus
import helm

proc counter(x: Exchange) {.passive.} =
  let s = sessionOf(x)
  let n = s.getInt("n", 0) + 1
  s.putInt("n", n)
  x.respond(text($n))

let app = stratus(newGraph())
  .around(withSessions(newMemoryStore(), developmentSessionConfig()))
  .mount("/", routes().get("/counter", counter))
```

Con SQLite (paquete `breeze`):

```nim
import siphon
import breeze

let db = openSessionsDb("sessions.db").unsafeGet()
case migrateSessions(db)
of Ok(_): discard
of Err(e): echo $e
let store = sqliteSessionStore(db)
```

`openSessionsDb` usa los defaults de siphon: WAL, `synchronous=NORMAL`,
`busy_timeout=5000`. El MVP usa una conexión dedicada protegida por un lock;
el pool por lane queda en el roadmap.

## API

| Símbolo | Qué hace |
|---|---|
| `SessionStore` | `get`, `save`, `destroy`, `purge`; proc fields |
| `newMemoryStore` | store en memoria, lock, TTL y máximo de entradas |
| `SessionConfig` | cookie, `lifetime`, `idleTimeout`, `hashIds`, `maxPayload`, `touchInterval` |
| `productionSessionConfig` | `__Host-sid`, Secure, 24h + 30m idle |
| `developmentSessionConfig` | `sid`, sin Secure |
| `withSessions(store, cfg)` | factory de `Middleware` |
| `sessionOf(x)` | handle de la request; detached si falta el middleware |
| `get`/`put`/`delete` | string |
| `getInt`/`putInt`/`getBool`/`putBool` | helpers tipados |
| `flash`/`takeFlash` | valor one-shot |
| `takeFlashAll` | consumir todo el flash (para Inertia) |
| `take` | leer y borrar un dato de sesión |
| `withInertiaSessions` | llena flash/errores/flags del adapter Inertia |
| `putErrors`/`flashErrors` | errores de validación para la próxima página |
| `markClearHistory`/`markEncryptHistory`/`markPreserveFragment` | flags de historial |
| `regenerate`/`destroy` | rotar ID / borrar sesión |

## Inertia

```nim
import stratus
import helm

let ia = withInertiaSessions(inertia(version = "1"))
let app = stratus(newGraph())
  .around(withSessions(store, cfg))   # primero: el provider necesita la sesión
  .around(inertiaMiddleware(ia))
  .mount("/", routes()...)
```

`putErrors` escribe `props.errors`; `flash` escribe `page.flash`;
`markClearHistory`, `markEncryptHistory` y `markPreserveFragment` setean los
flags de la próxima página. Todo se consume una vez.

El ejemplo completo vive en `stratus/examples/inertia/session`. Límite actual:
`Session.flash` guarda strings; para un flash con JSON arbitrario usá
`page.flash` o extendé el payload.

## Semántica

- Si el handler no toca la sesión y la cookie no es stale, no se crea fila
  ni se manda cookie.
- El ID tiene 32 bytes; el store guarda SHA-256 del ID por defecto.
- `regenerate` conserva datos, emite un ID nuevo y borra el registro viejo al
  guardar. El paquete de auth lo llama en login.
- `destroy` borra la fila y expira la cookie. El paquete de auth lo llama en
  logout.
- `lifetime` es absoluto desde `createdAt`; `idleTimeout` se mide desde
  `lastSeen`. El store guarda el mínimo; la cookie del navegador usa el
  lifetime absoluto y una cookie stale se expira.
- `touchInterval` debe ser menor que `idleTimeout` (o 0 para tocar en cada
  request). Si no, una sesión activa puede vencer en el store entre dos
  escrituras de `lastSeen`. `validateSessionConfig` lo rechaza.
- Si el handler no toca la sesión y la cookie es stale, solo se expira la
  cookie: no se crea una fila.
- `saveUninitialized=false`: no hay sesión para requests anónimas que no la
  usan.
- `sessionOf` sin middleware devuelve un handle detached: lecturas con
  default, escrituras no-op.

## Defaults

`productionSessionConfig()`:

- Cookie `__Host-sid`; Secure, HttpOnly, SameSite=Lax, Path=/.
- 24h absolutas + 30m idle.
- ID 256-bit, base64url sin padding.
- SHA-256 del ID en el store.
- Payload máximo 32 KiB.

`developmentSessionConfig()` usa `sid` y `Secure=false`.

## Tests

```sh
NIMONY=$HOME/Development/projects/nimony-src/bin/nimony ./ci/check.sh
NIMONY=$HOME/Development/projects/nimony-src/bin/nimony ./tests/session_integration.sh
NIMONY=$HOME/Development/projects/nimony-src/bin/nimony ./tests/examples_integration.sh
```

El integration compila el ejemplo con SQLite, levanta el server y verifica
cookie jar, visitas, CSRF y reset. `tests/test_inertia.nim` cubre el puente
Inertia: flash, errores y flags de historial consumidos una sola vez.

## Documentación

Antes de montar el middleware, validá la configuración:
`validateSessionConfig(cfg)` (el ejemplo lo hace al arrancar).

- [docs/design.md](docs/design.md)
- [docs/security.md](docs/security.md)
- [docs/roadmap.md](docs/roadmap.md) — próximos stores, sesiones y testing.
- [docs/enhancements/testing.md](docs/enhancements/testing.md) — reloj
  inyectable y fuzzing del payload (tentativos).

## Ejemplos

- `examples/app/`: integración completa con SQLite, sesión y CSRF; lee un
  `.env` opcional (`cp examples/app/.env.example examples/app/.env`) para el
  puerto y `ANCHOR_COOKIE_KEY`.
- `examples/memory/`: store en memoria y contador de visitas.
- `examples/flash/`: flash one-shot a través de un redirect.
- `examples/lifecycle/`: `regenerate` y `destroy` sin auth.
- El ejemplo Inertia con sesiones y flash está en
  `stratus/examples/inertia/session`.

Cada uno tiene su `run.sh`. Ver [examples/README.md](examples/README.md).