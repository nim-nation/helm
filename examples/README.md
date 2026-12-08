# helm examples

| Ejemplo | Qué muestra |
|---|---|
La integración completa (SQLite, sesión, CSRF) vive en el repo
`nim-nation/examples` (`apps/helm-app`); acá quedan solo los ejemplos que
compilan con las dependencias declaradas de helm.

| [`memory/`](memory/main.nim) | store en memoria y un contador de visitas |
| [`flash/`](flash/main.nim) | flash one-shot a través de un redirect |
| [`lifecycle/`](lifecycle/main.nim) | `regenerate` y `destroy` sin auth |

## Correr

```sh
NIMONY=nimony

./examples/memory/run.sh      # :18092
./examples/flash/run.sh       # :18093
./examples/lifecycle/run.sh   # :18094
```

`STRATUS_PORT` cambia el puerto.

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