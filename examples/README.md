# helm examples

| Ejemplo | Qué muestra |
|---|---|
| [`app/`](app/main.nim) | integración completa: SQLite, sesión, CSRF y curl |
| [`memory/`](memory/main.nim) | store en memoria y un contador de visitas |
| [`flash/`](flash/main.nim) | flash one-shot a través de un redirect |
| [`lifecycle/`](lifecycle/main.nim) | `regenerate` y `destroy` sin auth |

## Correr

```sh
NIMONY=$HOME/Development/projects/nimony-src/bin/nimony

./examples/memory/run.sh      # :18092
./examples/flash/run.sh       # :18093
./examples/lifecycle/run.sh   # :18094
./examples/app/run.sh         # :8099, SQLite + CSRF
```

`STRATUS_PORT` cambia el puerto. `examples/app` también lee un `.env`
opcional: copiá `examples/app/.env.example` a `examples/app/.env` para fijar
el puerto o `ANCHOR_COOKIE_KEY` sin exportarlos a mano.

### Flujo de `flash`

```sh
curl -c /tmp/flash.jar -b /tmp/flash.jar -L -s localhost:18093/
# saved
curl -c /tmp/flash.jar -b /tmp/flash.jar -s localhost:18093/next
# (vacío)
```

### Flujo de `lifecycle`

```sh
curl -c /tmp/life.jar -b /tmp/life.jar -s localhost:18094/visit
curl -c /tmp/life.jar -b /tmp/life.jar -s localhost:18094/login
curl -c /tmp/life.jar -b /tmp/life.jar -s localhost:18094/whoami
curl -c /tmp/life.jar -b /tmp/life.jar -s localhost:18094/logout
```

El `sid` cambia entre `/visit` y `/login` (`regenerate`) y la cookie se
expira en `/logout`.