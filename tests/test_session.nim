import std/[assertions, options, result, strutils, syncio, tables, times]
import helm/[session, store]
import ./harness

# A new session is attached and new, with typed helpers.
let s = newSession()
eqBool(s.attached(), true, "attached")
eqBool(s.isNew(), true, "is new")
eqBool(s.dirty, false, "not dirty yet")
s.put("name", "ada")
eqStr(s.get("name"), "ada", "put/get")
s.putInt("n", 7)
eqInt(s.getInt("n"), 7, "putInt/getInt")
eqInt(s.getInt("missing", 42), 42, "getInt default")
s.putBool("ok", true)
eqBool(s.getBool("ok"), true, "putBool/getBool")
eqBool(s.getBool("missing", true), true, "getBool default")
s.delete("name")
eqStr(s.get("name"), "", "delete")

# Flash is one-shot.
s.flash("notice", "saved")
eqStr(s.takeFlash("notice"), "saved", "flash read")
eqStr(s.takeFlash("notice"), "", "flash consumed")

# Regenerate keeps data and records the old key for deletion.
s.id = "old-id"
let oldId = s.id
s.regenerate()
check(s.id != oldId, "regenerate changes id")
eqStr(s.get("name"), "", "data kept after delete")
eqInt(s.getInt("n"), 7, "data kept after regenerate")
eqInt(s.oldKeys.len, 1, "old key recorded")
s.destroy()
eqBool(s.destroyed, true, "destroyed")

# Detached sessions are inert.
let d = newDetached()
eqBool(d.attached(), false, "detached")
d.put("x", "1")
eqStr(d.get("x"), "", "detached put is a no-op")

# Config validation.
case validateSessionConfig(productionSessionConfig())
of Ok(_): discard
of Err(e): raiseAssert("production config invalid: " & e.detail)
var bad = developmentSessionConfig()
bad.lifetime = initDuration(seconds = 0)
case validateSessionConfig(bad)
of Ok(_): raiseAssert("zero lifetime accepted")
of Err(e): eqInt(ord(e.kind), ord(seInvalidConfig), "zero lifetime rejected")

# A touch interval at or above the idle timeout can let an active session
# expire in the store before its lastSeen is rewritten.
bad = developmentSessionConfig()
bad.touchInterval = int(inSeconds(bad.idleTimeout))
case validateSessionConfig(bad)
of Ok(_): raiseAssert("touchInterval == idleTimeout accepted")
of Err(e): eqInt(ord(e.kind), ord(seInvalidConfig), "touch >= idle rejected")
bad.touchInterval = int(inSeconds(bad.idleTimeout)) - 1
case validateSessionConfig(bad)
of Ok(_): discard
of Err(e): raiseAssert("touch < idle rejected: " & e.detail)
bad = developmentSessionConfig()
bad.touchInterval = 0
case validateSessionConfig(bad)
of Ok(_): discard
of Err(e): raiseAssert("touch 0 rejected: " & e.detail)

# Token hashing is deterministic and configurable.
let cfg = developmentSessionConfig()
let k1 = storeKey(cfg, "abc")
let k2 = storeKey(cfg, "abc")
eqStr(k1, k2, "store key is deterministic")
check(k1 != "abc", "token is hashed")
var plain = cfg
plain.hashIds = false
eqStr(storeKey(plain, "abc"), "abc", "hashing can be disabled")

# Payload roundtrip, corruption and size limit.
var data = initTable[string, string]()
var flash = initTable[string, string]()
data["a"] = "1"
data["b"] = "two"
flash["notice"] = "hi"
case encodePayload(data, flash, 1024)
of Err(e): raiseAssert("encode: " & e.detail)
of Ok(payload):
  case decodePayload(payload, 1024)
  of Ok(p):
    eqStr(p.data.getOrDefault("a"), "1", "payload a")
    eqStr(p.data.getOrDefault("b"), "two", "payload b")
    eqStr(p.flash.getOrDefault("notice"), "hi", "payload flash")
  of Err(e): raiseAssert("decode: " & e.detail)
case decodePayload("x", 1024)
of Ok(_): raiseAssert("corrupt payload accepted")
of Err(e): eqInt(ord(e.kind), ord(seCorrupt), "corrupt rejected")
case encodePayload(data, flash, 8)
of Ok(_): raiseAssert("oversized payload accepted")
of Err(e): eqInt(ord(e.kind), ord(seTooLarge), "oversized rejected")

finish()