# helm — agent notes

- helm is the session package. It knows `anchor` (cookies) and Stratus
  (middleware), never auth, a principal, a password or SQL.
- Core modules (`helm/store`, `helm/session`, `helm/memory_store`) are
  std + `anchor/cookies`. Only `helm/http` imports `stratus/http` and
  `vessel`.
- The store contract is `SessionStore`: `get`, `save`, `destroy`, `purge`.
  `get` must answer `seNotFound` for an expired row; the middleware trusts
  it. The SQLite adapter belongs to `breeze`; do not import `siphon` here.
- `touchInterval` must be shorter than `idleTimeout` (or zero); otherwise an
  active session can expire between writes. `validateSessionConfig` rejects it.
- `withSessions` is a pure `func` factory returning a `{.passive, closure.}`
  handler. Mount it outermost so 404 fallbacks and route middleware see the
  binding.
- A request that never touches the session creates no row and sends no
  cookie. Do not “initialize” sessions eagerly.
- The cookie carries only an opaque 256-bit ID; the store key is SHA-256 of
  that ID by default. Do not store the raw token.
- `regenerate` and `destroy` are primitives for the auth package. helm does
  not know why they are called.
- The payload is versioned and length-delimited; it contains `data` and
  `flash`. Keep it opaque and bounded by `maxPayload`.
- Store errors before the handler are a 500; a save error after the handler
  replaces a non-streaming response with a 500. A streaming response cannot
  be replaced; document it.
- SQLite (`breeze/session_store`) stores the payload as a BLOB because the
  binary payload contains NUL bytes; using TEXT truncates at the first NUL.
- Future Inertia adapter is a documented revision, not part of the core.