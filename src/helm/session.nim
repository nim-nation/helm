## helm/session — session values, configuration and payload encoding.
##
## Core module: std + anchor/cookies. The Stratus middleware lives in
## helm/http, so this module stays usable without the HTTP layer.

import std/[result, strutils, tables, times]
import std/crypto/sha2
import anchor/[cookies, crypto]
import ./store

type
  SessionPayload* = object
    data*: Table[string, string]
    flash*: Table[string, string]

  SessionConfig* = object
    cookie*: CookieConfig
    lifetime*: Duration
    idleTimeout*: Duration
    hashIds*: bool
    maxPayload*: int
    touchInterval*: int64

  Session* = ref object
    ## A request-scoped handle. Fields are exported for helm/http; they are
    ## not part of the app-facing API.
    id*: string
    data*: Table[string, string]
    flash*: Table[string, string]
    oldKeys*: seq[string]
    createdAt*: int64
    lastSeen*: int64
    dirty*: bool
    created*: bool
    destroyed*: bool
    attached*: bool
    randomFailed*: bool

const
  PayloadVersion = 1'u8
  MaxPayloadDefault = 32 * 1024

proc nowUnix(): int64 =
  toUnix(getTime())

func storeKey*(cfg: SessionConfig; id: string): string =
  ## The key a store sees. Hashing the session token at rest means a database
  ## leak does not hand over live cookies.
  if cfg.hashIds:
    result = hexEncode(sha256(id))
  else:
    result = id

func productionSessionConfig*(): SessionConfig =
  ## 24h absolute + 30m idle, Secure cookie, token hashed in the store.
  let lifetime = initDuration(hours = 24)
  SessionConfig(
    cookie: productionCookieConfig("__Host-sid"),
    lifetime: lifetime,
    idleTimeout: initDuration(minutes = 30),
    hashIds: true,
    maxPayload: MaxPayloadDefault,
    touchInterval: 60)

func developmentSessionConfig*(): SessionConfig =
  ## The same policy without Secure, for http://localhost.
  let lifetime = initDuration(hours = 24)
  SessionConfig(
    cookie: developmentCookieConfig("sid"),
    lifetime: lifetime,
    idleTimeout: initDuration(minutes = 30),
    hashIds: true,
    maxPayload: MaxPayloadDefault,
    touchInterval: 60)

proc validateSessionConfig*(cfg: SessionConfig): Result[bool, StoreError] =
  if inSeconds(cfg.lifetime) <= 0:
    return err[bool, StoreError](
      storeError(seInvalidConfig, "session lifetime must be positive"))
  if inSeconds(cfg.idleTimeout) < 0:
    return err[bool, StoreError](
      storeError(seInvalidConfig, "session idle timeout cannot be negative"))
  if inSeconds(cfg.idleTimeout) > inSeconds(cfg.lifetime):
    return err[bool, StoreError](
      storeError(seInvalidConfig, "idle timeout exceeds lifetime"))
  if cfg.maxPayload <= 0:
    return err[bool, StoreError](
      storeError(seInvalidConfig, "session maxPayload must be positive"))
  if cfg.touchInterval < 0:
    return err[bool, StoreError](
      storeError(seInvalidConfig, "session touchInterval cannot be negative"))
  if inSeconds(cfg.idleTimeout) > 0 and
     cfg.touchInterval >= inSeconds(cfg.idleTimeout):
    return err[bool, StoreError](storeError(seInvalidConfig,
      "touchInterval must be shorter than idleTimeout"))
  case validateCookieConfig(cfg.cookie)
  of Err(e):
    result = err[bool, StoreError](
      storeError(seInvalidConfig, e.detail))
  of Ok(_):
    result = ok[bool, StoreError](true)

# ---------------------------------------------------------------- payload --

func writeU32(buf: var string; v: int) =
  buf.add char((v shr 24) and 0xff)
  buf.add char((v shr 16) and 0xff)
  buf.add char((v shr 8) and 0xff)
  buf.add char(v and 0xff)

proc readU32(s: string; pos: var int): Result[int, StoreError] =
  if pos + 4 > s.len:
    return err[int, StoreError](
      storeError(seCorrupt, "session payload is truncated"))
  let v = (int(ord(s[pos])) shl 24) or (int(ord(s[pos + 1])) shl 16) or
          (int(ord(s[pos + 2])) shl 8) or int(ord(s[pos + 3]))
  pos += 4
  result = ok[int, StoreError](v)

proc writeTable(buf: var string; t: Table[string, string];
                maxBytes: int): Result[bool, StoreError] =
  writeU32(buf, t.len)
  for (key, value) in t.pairs:
    if key.len > 0xffffffff or value.len > 0xffffffff:
      return err[bool, StoreError](
        storeError(seTooLarge, "session entry is too large"))
    if buf.len + 8 + key.len + value.len > maxBytes:
      return err[bool, StoreError](
        storeError(seTooLarge, "session payload exceeds maxPayload"))
    writeU32(buf, key.len)
    buf.add key
    writeU32(buf, value.len)
    buf.add value
  result = ok[bool, StoreError](true)

proc encodePayload*(data, flash: Table[string, string];
                    maxBytes: int): Result[string, StoreError] =
  var buf = ""
  buf.add char(PayloadVersion)
  case writeTable(buf, data, maxBytes)
  of Err(e): return err[string, StoreError](e)
  of Ok(_): discard
  case writeTable(buf, flash, maxBytes)
  of Err(e): return err[string, StoreError](e)
  of Ok(_): discard
  if buf.len > maxBytes:
    return err[string, StoreError](
      storeError(seTooLarge, "session payload exceeds maxPayload"))
  result = ok[string, StoreError](buf)

proc readTable(s: string; pos: var int; maxBytes: int;
               t: var Table[string, string]): Result[bool, StoreError] =
  case readU32(s, pos)
  of Err(e): return err[bool, StoreError](e)
  of Ok(count):
    var i = 0
    while i < count:
      case readU32(s, pos)
      of Err(e): return err[bool, StoreError](e)
      of Ok(klen):
        if klen < 0 or pos + klen > s.len:
          return err[bool, StoreError](
            storeError(seCorrupt, "session key is truncated"))
        let key = s[pos ..< pos + klen]
        pos += klen
        case readU32(s, pos)
        of Err(e): return err[bool, StoreError](e)
        of Ok(vlen):
          if vlen < 0 or pos + vlen > s.len:
            return err[bool, StoreError](
              storeError(seCorrupt, "session value is truncated"))
          let value = s[pos ..< pos + vlen]
          pos += vlen
          t[key] = value
          if pos > maxBytes:
            return err[bool, StoreError](
              storeError(seTooLarge, "session payload exceeds maxPayload"))
      inc i
  result = ok[bool, StoreError](true)

proc decodePayload*(payload: string; maxBytes: int): Result[SessionPayload, StoreError] =
  if payload.len == 0 or payload.len > maxBytes:
    return err[SessionPayload, StoreError](
      storeError(seCorrupt, "session payload is empty or too large"))
  if ord(payload[0]) != int(PayloadVersion):
    return err[SessionPayload, StoreError](
      storeError(seCorrupt, "unknown session payload version"))
  var pos = 1
  var data = initTable[string, string]()
  var flash = initTable[string, string]()
  case readTable(payload, pos, maxBytes, data)
  of Err(e): return err[SessionPayload, StoreError](e)
  of Ok(_): discard
  case readTable(payload, pos, maxBytes, flash)
  of Err(e): return err[SessionPayload, StoreError](e)
  of Ok(_): discard
  if pos != payload.len:
    return err[SessionPayload, StoreError](
      storeError(seCorrupt, "session payload has trailing bytes"))
  result = ok[SessionPayload, StoreError](
    SessionPayload(data: data, flash: flash))

# ------------------------------------------------------------------ ids ----

proc newSessionId*(): Result[string, StoreError] =
  case randomBytes(32)
  of Err(_):
    result = err[string, StoreError](
      storeError(seUnavailable, "the system CSPRNG failed"))
  of Ok(b):
    result = ok[string, StoreError](encodeB64(b))

# --------------------------------------------------------------- sessions --

func newDetached*(): Session =
  Session(data: initTable[string, string](),
          flash: initTable[string, string](),
          attached: false)

proc newAttached*(): Session =
  let now = nowUnix()
  Session(id: "", data: initTable[string, string](),
          flash: initTable[string, string](), oldKeys: @[],
          createdAt: now, lastSeen: now, dirty: false, created: true,
          destroyed: false, attached: true, randomFailed: false)

proc loadedSession*(id: string; rec: SessionRecord;
                    payload: SessionPayload): Session =
  Session(id: id, data: payload.data, flash: payload.flash,
          oldKeys: @[], createdAt: rec.createdAt, lastSeen: rec.lastSeen,
          dirty: false, created: false, destroyed: false, attached: true,
          randomFailed: false)

proc newSession*(): Session =
  ## A standalone in-memory session for tests and utilities.
  result = newAttached()

func attached*(s: Session): bool =
  s.attached

func isNew*(s: Session): bool =
  s.created

func get*(s: Session; key: string): string =
  result = s.data.getOrDefault(key)

proc put*(s: Session; key, value: string) =
  if not s.attached or s.destroyed:
    return
  s.data[key] = value
  s.dirty = true

proc delete*(s: Session; key: string) =
  if not s.attached or s.destroyed:
    return
  if s.data.hasKey(key):
    s.data.del(key)
    s.dirty = true

proc getInt*(s: Session; key: string; default = 0): int =
  let text = s.data.getOrDefault(key)
  if text.len == 0:
    return default
  try:
    result = parseInt(text)
  except:
    result = default

proc putInt*(s: Session; key: string; value: int) =
  s.put(key, $value)

func getBool*(s: Session; key: string; default = false): bool =
  let text = toLowerAscii(s.data.getOrDefault(key))
  if text == "1" or text == "true" or text == "yes":
    result = true
  elif text == "0" or text == "false" or text == "no":
    result = false
  else:
    result = default

proc putBool*(s: Session; key: string; value: bool) =
  if value:
    s.put(key, "1")
  else:
    s.put(key, "0")

proc flash*(s: Session; key, value: string) =
  if not s.attached or s.destroyed:
    return
  s.flash[key] = value
  s.dirty = true

proc takeFlash*(s: Session; key: string): string =
  if not s.attached or s.destroyed:
    return ""
  if s.flash.hasKey(key):
    result = s.flash.getOrDefault(key)
    s.flash.del(key)
    s.dirty = true
  else:
    result = ""

proc takeFlashAll*(s: Session): seq[(string, string)] =
  ## Consume every flash entry, in table order. Used by an adapter that
  ## renders flash into a page and must not leave it for the next request.
  result = @[]
  if not s.attached or s.destroyed:
    return
  let snapshot = s.flash
  for k, v in snapshot:
    result.add (k, v)
  if result.len > 0:
    s.flash.clear()
    s.dirty = true

proc take*(s: Session; key: string): string =
  ## Read and remove a session data value. `takeFlash` is the flash variant.
  if not s.attached or s.destroyed:
    return ""
  if s.data.hasKey(key):
    result = s.data.getOrDefault(key)
    s.data.del(key)
    s.dirty = true
  else:
    result = ""

proc regenerate*(s: Session) =
  ## Replace the session token, keep the data. The auth package calls this
  ## on login; the old record is deleted when the middleware saves.
  if not s.attached or s.destroyed:
    return
  if s.id.len > 0:
    s.oldKeys.add s.id
  case newSessionId()
  of Ok(id):
    s.id = id
    s.createdAt = nowUnix()
    s.lastSeen = s.createdAt
    s.dirty = true
    s.created = true
  of Err(_):
    s.randomFailed = true

proc destroy*(s: Session) =
  ## Delete the row and expire the cookie after the handler answers.
  if not s.attached:
    return
  s.destroyed = true
  s.dirty = true