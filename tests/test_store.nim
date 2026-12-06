import std/[assertions, result, syncio, times]
import helm/[store, memory_store]
import ./harness

# A tiny helper so the test can create a record without the session layer.
proc record(key: string; expiresAt: int64): SessionRecord =
  let now = toUnix(getTime())
  SessionRecord(key: key, payload: "payload", createdAt: now,
                lastSeen: now, expiresAt: expiresAt)

let mem = newMemoryStore()
let now = toUnix(getTime())

case mem.get("missing")
of Ok(_): raiseAssert("missing key returned a record")
of Err(e): eqInt(ord(e.kind), ord(seNotFound), "missing is not found")

case mem.save(record("a", now + 1000))
of Ok(_): discard
of Err(e): raiseAssert("save: " & e.detail)
case mem.get("a")
of Ok(r): eqStr(r.key, "a", "get saved record")
of Err(e): raiseAssert("get: " & e.detail)

case mem.destroy("a")
of Ok(found): eqBool(found, true, "destroy found")
of Err(e): raiseAssert("destroy: " & e.detail)
case mem.destroy("a")
of Ok(found): eqBool(found, false, "destroy missing")
of Err(e): raiseAssert("destroy missing: " & e.detail)

# Expired records are not returned and are purged.
discard mem.save(record("old", now - 1))
case mem.get("old")
of Ok(_): raiseAssert("expired record returned")
of Err(e): eqInt(ord(e.kind), ord(seNotFound), "expired is not found")

discard mem.save(record("purge", now - 10))
case mem.purge(now)
of Ok(n): check(n >= 1, "purge removed at least one")
of Err(e): raiseAssert("purge: " & e.detail)

# maxEntries evicts the oldest lastSeen when full.
let bounded = newMemoryStore(maxEntries = 2)
discard bounded.save(record("one", now + 1000))
discard bounded.save(record("two", now + 1000))
discard bounded.save(record("three", now + 1000))
var present = 0
case bounded.get("one")
of Ok(_): inc present
of Err(_): discard
case bounded.get("two")
of Ok(_): inc present
of Err(_): discard
case bounded.get("three")
of Ok(_): inc present
of Err(_): discard
eqInt(present, 2, "bounded store keeps two")

finish()