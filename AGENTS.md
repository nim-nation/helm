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
- `helm/inertia` is the Inertia bridge: it fills the adapter's flash,
  validation-error and history providers from `takeFlashAll`, `take` and the
  session flags. Mount `withSessions` outermost. The bridge consumes each
  value once; the page object stays unaware of sessions.
- `Session.flash` is `Table[string, string]`; flash values are strings. A
  richer value goes through `page.flash(name, value)` or a payload change.
- Full-stack demos (sessions+SQLite, pulse live props, Inertia sessions)
  live in the `nim-nation/examples` repo, not here: this package stays
  standalone with only its declared deps. `loam` is not a helm dependency.
- Nimony resolves exported routines attached to an argument's nominal type
  without an import (`doc/language.md`, "Routines attached to argument
  types"). That is spec; non-exported procs stay hidden. Do not report it as
  a compiler bug or add placeholder imports to silence it.
