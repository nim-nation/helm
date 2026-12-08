# helm — roadmap

## Stores

- PostgreSQL y Redis como packages/adapters; el contrato `SessionStore` no
  cambia.
- `DbPool` por lane; requiere que `siphon.DbPool.forCurrentThread()` use
  `threadIdx`/`isPoolWorker()` y que el runtime exponga el lane.
- Store con CAS/version para escrituras concurrentes de la misma sesión.
- Purga programada (job/CLI) en vez de oportunista.
- Cifrado del payload en reposo.

## Sesiones

- Administración: listar y revocar sesiones por usuario/dispositivo.
- Múltiples sesiones por request (named sessions).
- Cookie-store stateless (firmada/cifrada) como opción explícita; documentar
  replay y logout no revocable.
- Detección de replay/robo de token.
- Binding configurable a User-Agent/IP (opt-in, no default).
- Límite de sesiones activas por usuario.
- `remember-me` pertenece al paquete de auth; helm solo expone primitivas.
- Rotación de token por intervalo, no solo en login.
- Métricas y auditoría (creadas, renovadas, destruidas, errores de store).
- Chunked cookies si un proyecto decide meter estado en la cookie.

## Inertia (implementado)

`helm/inertia` existe: `withInertiaSessions(ia)` llena los providers de
flash, errores y flags de historial; `putErrors`/`flashErrors` y los
`mark*` viven ahí. El contrato está en `stratus/docs/inertia.md`.

Pendiente en esta línea:

- flash con JSON arbitrario (hoy `Session.flash` es `Table[string, string]`);
- reflash explícito cuando una página se convierte en 409 después de consumir
  flash (caso borde de fragment/external redirect);
- el `auth` prop lo provee el paquete de auth, no helm; `anchor` no necesita
  adapter Inertia.

## Fuera de helm

- Login/logout, guards, roles, principal, PBKDF2: paquete de auth.
- JWT/JOSE: `sigil` (ya existe aparte).
- Rate limiting, MFA, OAuth/OIDC, password reset: paquete de auth. El
  cliente OAuth2 vive en `oath/oauth` + `breeze/oauth`; helm solo aporta
  sesiones.

## Testing (mejoras tentativas)

- Reloj inyectable para probar vencimiento idle/absoluto sin `sleep`.
- Fuzzing determinista de `decodePayload` y del roundtrip del payload.
- Ver [enhancements/testing.md](enhancements/testing.md).
