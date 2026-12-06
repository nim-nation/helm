# helm — enhancements de testing

Estado: **tentativo**. No está implementado en 0.1.0 y no bloquea el MVP.

## Reloj inyectable para vencimiento idle/absoluto

Hoy `nowUnix()` llama a `std/times` desde el middleware y el store. Eso hace
que los tests de expiración dependan de `sleep` o de reescribir
`expiresAt` a mano.

Objetivo: probar de forma determinista:

- absoluto: `createdAt + lifetime`, independiente de la actividad;
- idle: `lastSeen + idleTimeout`, extendido por actividad;
- `expiresAt = min(absoluto, idle)` en el store;
- `Max-Age`/`Expires` de la cookie = lifetime absoluto;
- `regenerate` reinicia `createdAt` y por lo tanto el absoluto;
- una cookie stale se expira en la próxima request.

Diseño tentativo (preferido):

1. Extraer funciones puras en `helm/session`:
   `absoluteExpiry(cfg, createdAt)`, `idleExpiry(cfg, lastSeen)`,
   `effectiveExpiry(cfg, createdAt, lastSeen, now)` y
   `isExpired(expiresAt, now)`.
2. Testear esas funciones con `now` fijo, sin tocar el reloj global.
3. Para el middleware, agregar un reloj opcional en
   `withSessions(store, cfg, now = systemNow)` o un `clock` en
   `SessionConfig` con default al reloj del sistema. Evitar una variable
   global mutable: rompe concurrencia y tests paralelos.
4. El store sigue usando su propio `now` en `get`/`purge`; el test le pasa
   timestamps explícitos o un store fake.

Alternativa: un objeto `Clock` con `now(): int64` dentro de
`SessionConfig`. Es más explícito, pero agrega un campo y una indirección por
request; decidirlo con una medición mínima.

Casos: límite exacto (`now == expiresAt`), un segundo antes y después,
`idleTimeout = 0` (desactivado), `lifetime < idleTimeout` (rechazado),
`touchInterval` en el límite, `regenerate` y `destroy`.

## Fuzzing del payload de sesión

Objetivo: que `decodePayload` sea total y acotado con bytes corruptos.

Alcance:

- `decodePayload(arbitrary, maxPayload)`: nunca lanza; rechaza versión
  desconocida, truncamiento, longitudes imposibles y bytes extra; no asigna
  más que `maxPayload`.
- `encodePayload`/`decodePayload` con tablas aleatorias: roundtrip exacto,
  incluidos NUL y UTF-8; el límite se respeta al codificar y al decodificar.
- Mutaciones de un payload válido: flip de bytes, truncar, cambiar counts y
  longitudes, duplicar claves.

Enfoque tentativo: el mismo harness determinista que `anchor` (seed fija,
corpus de mutaciones, 10k–50k casos). Cada bug encontrado deja un test de
regresión. Un fuzzer externo es opcional y queda fuera de CI.
