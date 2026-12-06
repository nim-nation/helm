# helm — diseño

`helm` implementa sesiones server-side: el cliente recibe un ID opaco, el
estado vive en un `SessionStore`, y el middleware carga/guarda alrededor del
handler.

## Capas

```text
helm/store.nim         SessionStore, SessionRecord, StoreError
helm/session.nim       Session, SessionConfig, payload, TTL
helm/memory_store.nim  store en memoria con Lock
helm/http.nim          withSessions / sessionOf (Stratus + vessel)
helm/inertia.nim       withInertiaSessions, flash/errors/history providers
```

`store`, `session` y `memory_store` compilan sin Stratus. `http` es el único
módulo que conoce `Exchange`, `Response`, `Middleware` y `LocalKey`.

## Ciclo de una request

1. `withSessions` lee la cookie de sesión (`anchor/http`).
2. Si hay ID, hashea el token si `hashIds` y llama `store.get`.
3. Si no hay fila o está vencida, crea una sesión nueva en memoria. Un store
   no disponible responde 500 antes del handler.
4. Bindea la sesión con `LocalKey` y llama `next(x)`.
5. Después del handler:
   - `destroy`: borra la fila y expira la cookie.
   - `dirty`: calcula vencimiento, codifica el payload, guarda, emite cookie y
     borra IDs viejos de `regenerate`.
   - sin cambios: no escribe ni manda cookie; si la cookie era stale, la
     expira.

`saveUninitialized=false` es la consecuencia: una request anónima que no usa
la sesión no crea estado.

## Payload

`Session.data` y `Session.flash` son `Table[string, string]`. Se serializan con
un formato propio, versionado y con longitudes:

```text
version:u8
dataCount:u32, (keyLen:u32 key valueLen:u32 value)*
flashCount:u32, (keyLen:u32 key valueLen:u32 value)*
```

Sin JSON en el core. El límite `maxPayload` se chequea al codificar y al
decodificar. Un payload corrupto o de versión desconocida se trata como
sesión nueva y se borra la fila.

## IDs y rotación

- 32 bytes de `std/crypto/sysrand`, base64url sin padding.
- El store ve `SHA-256(id)` por defecto; la cookie lleva el ID crudo.
- `regenerate` crea un ID nuevo, conserva datos y guarda el ID viejo en
  `oldKeys`; al guardar se borra el registro viejo.
- `destroy` marca la sesión; el middleware borra la fila y emite una cookie
  vencida.

## Tiempo

- `lifetime`: absoluto desde `createdAt`.
- `idleTimeout`: desde `lastSeen`; 0 lo desactiva.
- `expiresAt = min(createdAt + lifetime, now + idleTimeout)` en el store.
- La cookie del navegador usa el lifetime absoluto; el store aplica el idle.
  Si el store rechaza una cookie stale, el middleware la expira.
- Toda respuesta con el middleware agrega `Vary: Cookie` (preservando
  `Vary` existentes) para que un cache no mezcle respuestas con sesión y sin
  sesión.
- `touchInterval`: cuánto puede pasar antes de reescribir `lastSeen` en una
  request de solo lectura; evita un write por request. Debe ser menor que
  `idleTimeout` (o 0), o una sesión activa puede vencer entre dos writes.
- `validateSessionConfig` rechaza `touchInterval >= idleTimeout`.

## Stores

`SessionStore` es un `ref object` con proc fields (mismo patrón que
`FaultRenderer`): `get`, `save`, `destroy`, `purge`. Los errores son valores:

- `seNotFound`: esperado; sesión nueva. El contrato exige que `get`
  devuelva `seNotFound` para una fila vencida; el middleware no revalida
  `expiresAt`.
- `seCorrupt`: payload inválido al decodificar; borrar y sesión nueva. Si
  `store.get` devuelve `seCorrupt`, es una fila/DB corrupta y responde 500.
- `seUnavailable`: 500.
- `seTooLarge`: payload excedido; 500.
- `seInvalidConfig`: error de arranque.

`MemoryStore` usa `Lock`, TTL, purga y un máximo de entradas con expulsión del
`lastSeen` más viejo. Es single-process.

`breeze/session_store` implementa el adapter SQLite. Usa una conexión dedicada
y un lock, y guarda el payload como BLOB (el payload binario contiene NUL; un
TEXT lo truncaría).

## Montaje

```nim
let app = stratus(newGraph())
  .around(withSessions(store, cfg))   # outermost
  .around(csrfMiddleware(csrfCfg))    # anchor
  .mount("/", routes()...)
```

`withSessions` es una fábrica pura: corre en `seal()`, no por request. El
`Handler` que devuelve es `{.passive, closure.}`.

## Fallos

- Store no disponible al cargar: 500 antes del handler.
- Error al guardar después del handler: si la respuesta es bytes/empty, se
  reemplaza por 500; si es stream/upgrade, no se puede reemplazar y se
  documenta la limitación.
- El borrado de un ID viejo (`regenerate`) es best-effort; si falla, el ID
  viejo podría seguir siendo válido. Es una limitación del MVP.

## Lo que helm no hace

- No modela usuarios, roles, passwords ni login/logout.
- No implementa remember-me, rate limit, MFA, OAuth ni revocación de sesiones
  por usuario.
- No cifra el payload en el store.
- No soporta múltiples sesiones por request ni cookie-store stateless.
- `helm/inertia` solo mueve strings de flash; un flash con JSON arbitrario
  pasa por `page.flash` o por extender el payload.