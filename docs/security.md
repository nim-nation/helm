# helm — seguridad

## Cookie

`productionSessionConfig()`:

- `__Host-sid`: Secure, Path=/, sin Domain.
- HttpOnly, SameSite=Lax.
- `Max-Age`/`Expires` = lifetime absoluto. El store aplica el idle más
  corto; una cookie stale se expira en la próxima request.

`developmentSessionConfig()` usa `sid` y `Secure=false` para localhost.

## Token

- 32 bytes (256 bits) de CSPRNG.
- Base64url sin padding.
- El store guarda SHA-256 del token; una filtración de la DB no entrega
  cookies vivas.
- No se firma la cookie de sesión: el token es aleatorio y un valor forjado
  no tiene fila. La firma se usa para cookies de valor (CSRF) en `anchor`.

## Ciclo de vida

- ID nuevo en `regenerate`; el paquete de auth debe llamarlo al login y en
  cambios de privilegio.
- `destroy` en logout.
- `lifetime` absoluto + `idleTimeout`; el vencimiento efectivo es el mínimo.
  `touchInterval` debe ser menor que `idleTimeout`; si no, una sesión activa
  puede vencer entre dos actualizaciones de `lastSeen`.
- `saveUninitialized=false`: no se crea una fila por crawler o healthcheck.

## Payload

- Límite 32 KiB por defecto.
- Versionado; un payload corrupto no se interpreta.
- El payload no está cifrado en el store. No guardar secretos de larga vida
  ahí; usar el store como estado de sesión, no como vault.
- El store guarda un hash del ID, no el ID.

## Store

- `MemoryStore` es single-process; no usar en multi-proceso.
- SQLite MVP: base dedicada `sessions.db`, WAL, `busy_timeout`, una conexión
  protegida por `Lock`.
- El adapter guarda el payload como BLOB para no truncar en NUL.
- Un store caído no degrada a “anónimo”: responde 500.
- El store debe devolver `seNotFound` para filas vencidas; el middleware
  confía en esa decisión y no vuelve a leer `expiresAt`.

## Ataques

- **Fixation**: `regenerate` antes de elevar privilegio.
- **Replay**: el token es bearer; TLS es obligatorio. `destroy` revoca la fila
  (a diferencia de una cookie-store stateless).
- **XSS**: una cookie HttpOnly no es legible por JS, pero un XSS puede actuar
  como el usuario. No hay defensa mágica.
- **CSRF**: `helm` no lo implementa; usar `anchor/csrf`. SameSite=Lax es
  defensa en profundidad.
- **Timing/enumeración**: el ID es aleatorio; no se enumeran sesiones.
- **Logs**: no loguear el valor de la cookie ni el ID.

## Limitaciones conocidas

- No hay rate limiting, bloqueo de cuenta, MFA ni auditoría.
- No hay administración/listado/revocación masiva de sesiones.
- No hay binding a User-Agent/IP (frágil y no recomendado como única
  defensa).
- Un fallo al borrar un ID viejo deja ese ID potencialmente válido hasta su
  vencimiento.
- Una respuesta streaming no se puede reemplazar por 500 si falla el save.