## helm/http — the Stratus session middleware.
##
## Loads a session by cookie, binds it into the request scope, lets the
## handler mutate it, then saves only if it changed. A request that never
## touches the session creates no row and sends no cookie.

import std/[assertions, options, result, strutils, times]
import vessel
import stratus/http
import anchor/[cookies, http]
import ./[session, store]

{.feature: "assumeSync".}

var kSession = localKey[Session]("helm.session")

proc addVaryCookie(r: var Response) =
  ## A response that depends on the session must not be cached as if it were
  ## anonymous. Keep existing Vary tokens.
  let current = r.headers.get("Vary")
  if current.len == 0:
    r.headers.setHeader("Vary", "Cookie")
  elif not toLowerAscii(current).contains("cookie"):
    r.headers.setHeader("Vary", current & ", Cookie")

func withSessions*(store: SessionStore; cfg: SessionConfig): Middleware =
  ## A pure factory. It runs once in seal(); the returned handler runs per
  ## request. Mount it outermost so every route and 404 sees the binding.
  assert(inSeconds(cfg.lifetime) > 0, "session lifetime must be positive")
  assert(inSeconds(cfg.idleTimeout) >= 0,
         "session idleTimeout cannot be negative")
  assert(inSeconds(cfg.idleTimeout) <= inSeconds(cfg.lifetime),
         "session idleTimeout must not exceed lifetime")
  assert(cfg.touchInterval >= 0,
         "session touchInterval cannot be negative")
  assert(inSeconds(cfg.idleTimeout) == 0 or
         cfg.touchInterval < inSeconds(cfg.idleTimeout),
         "session touchInterval must be shorter than idleTimeout")
  assert(cfg.maxPayload > 0, "session maxPayload must be positive")
  assert(cfg.cookie.name.len > 0, "session cookie name cannot be empty")
  result = proc (next: Handler): Handler {.closure.} =
    result = proc (x: Exchange) {.passive, closure.} =
      let jar = cookies(x)
      let rawId = jar.get(cfg.cookie.name)
      var stale = false
      var s: Session
      if rawId.len > 0:
        let key = storeKey(cfg, rawId)
        case store.get(key)
        of Ok(rec):
          case decodePayload(rec.payload, cfg.maxPayload)
          of Ok(p):
            s = loadedSession(rawId, rec, p)
            if inSeconds(cfg.idleTimeout) > 0:
              let now = toUnix(getTime())
              let elapsed = now - rec.lastSeen
              if elapsed >= cfg.touchInterval:
                s.dirty = true
          of Err(_):
            discard store.destroy(key)
            stale = true
            s = newAttached()
        of Err(e):
          if e.kind == seNotFound:
            stale = true
            s = newAttached()
          else:
            x.fail(internal("session store: " & e.detail))
            return
      else:
        s = newAttached()

      x.scope.bindLocal(kSession, s)
      next(x)
      if x.isAnswered:
        addVaryCookie(x.pending)

      if s.randomFailed:
        case x.pending.body
        of bkEmpty, bkBytes:
          x.pending = text("Internal Server Error", 500)
        of bkStream, bkUpgrade:
          discard
        return

      if s.destroyed:
        var failed = false
        if s.id.len > 0:
          case store.destroy(storeKey(cfg, s.id))
          of Err(_): failed = true
          of Ok(_): discard
        var i = 0
        while i < s.oldKeys.len:
          case store.destroy(storeKey(cfg, s.oldKeys[i]))
          of Err(_): failed = true
          of Ok(_): discard
          inc i
        var c = cookie(cfg.cookie, "")
        c.maxAge = -1
        c.expires = some(fromUnix(0))
        x.setCookie(c)
        if failed:
          case x.pending.body
          of bkEmpty, bkBytes:
            x.pending = text("Internal Server Error", 500)
          of bkStream, bkUpgrade:
            discard
        return

      if not s.dirty:
        if stale:
          var c = cookie(cfg.cookie, "")
          c.maxAge = -1
          c.expires = some(fromUnix(0))
          x.setCookie(c)
        return

      if s.id.len == 0:
        case newSessionId()
        of Ok(id):
          s.id = id
        of Err(_):
          case x.pending.body
          of bkEmpty, bkBytes:
            x.pending = text("Internal Server Error", 500)
          of bkStream, bkUpgrade:
            discard
          return

      let now = toUnix(getTime())
      if s.createdAt == 0:
        s.createdAt = now
      s.lastSeen = now
      let absolute = s.createdAt + inSeconds(cfg.lifetime)
      var expiresAt = absolute
      if inSeconds(cfg.idleTimeout) > 0:
        let idle = now + inSeconds(cfg.idleTimeout)
        if idle < expiresAt:
          expiresAt = idle

      case encodePayload(s.data, s.flash, cfg.maxPayload)
      of Err(_):
        case x.pending.body
        of bkEmpty, bkBytes:
          x.pending = text("Internal Server Error", 500)
        of bkStream, bkUpgrade:
          discard
      of Ok(payload):
        let rec = SessionRecord(
          key: storeKey(cfg, s.id),
          payload: payload,
          createdAt: s.createdAt,
          lastSeen: now,
          expiresAt: expiresAt)
        case store.save(rec)
        of Err(_):
          case x.pending.body
          of bkEmpty, bkBytes:
            x.pending = text("Internal Server Error", 500)
          of bkStream, bkUpgrade:
            discard
        of Ok(_):
          var c = cookie(cfg.cookie, s.id)
          # The browser cookie lives for the absolute lifetime; the store
          # enforces the (shorter) idle deadline. A stale cookie is expired
          # on the next request.
          let remaining = absolute - now
          if remaining > 0:
            c.maxAge = int(remaining)
          else:
            c.maxAge = 1
          c.expires = some(fromUnix(absolute))
          x.setCookie(c)
          var i = 0
          while i < s.oldKeys.len:
            discard store.destroy(storeKey(cfg, s.oldKeys[i]))
            inc i
          s.oldKeys = @[]

proc sessionOf*(x: Exchange): Session =
  ## The request's session. Without the middleware this is a detached handle:
  ## reads return the defaults and writes are no-ops.
  case x.scope.local(kSession)
  of Ok(s):
    result = s
  of Err(_):
    result = newDetached()