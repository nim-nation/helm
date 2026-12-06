## helm/memory_store — a locked in-memory SessionStore.
##
## Single-process only. It is the default for tests and the development path;
## production uses the SQLite adapter in breeze.

import std/[locks, result, tables, times]
import ./store

type
  MemoryState = ref object
    lock: Lock
    entries: Table[string, SessionRecord]
    maxEntries: int

proc purgeExpired(st: MemoryState; now: int64): int =
  var expired: seq[string] = @[]
  for (key, rec) in uncheckedBorrow(st.entries).pairs:
    if rec.expiresAt <= now:
      expired.add key
  var i = 0
  while i < expired.len:
    st.entries.del(expired[i])
    inc i
  result = expired.len

proc newMemoryStore*(maxEntries = 10_000): SessionStore =
  ## A thread-safe store. `maxEntries <= 0` means unlimited.
  let st = MemoryState(entries: initTable[string, SessionRecord](),
                       maxEntries: maxEntries)
  initLock(st.lock)

  result = SessionStore(
    get: proc (key: string): Result[SessionRecord, StoreError] {.closure.} =
      acquire(st.lock)
      try:
        let now = toUnix(getTime())
        if not st.entries.hasKey(key):
          return err[SessionRecord, StoreError](
            storeError(seNotFound, key))
        let rec = st.entries.getOrDefault(key)
        if rec.expiresAt <= now:
          st.entries.del(key)
          return err[SessionRecord, StoreError](
            storeError(seNotFound, key))
        result = ok[SessionRecord, StoreError](rec)
      finally:
        release(st.lock),

    save: proc (r: SessionRecord): Result[bool, StoreError] {.closure.} =
      acquire(st.lock)
      try:
        let now = toUnix(getTime())
        if st.maxEntries > 0 and not st.entries.hasKey(r.key) and
           st.entries.len >= st.maxEntries:
          discard purgeExpired(st, now)
          if st.entries.len >= st.maxEntries:
            var oldestKey = ""
            var oldest = high(int64)
            for (key, rec) in uncheckedBorrow(st.entries).pairs:
              if rec.lastSeen <= oldest:
                oldest = rec.lastSeen
                oldestKey = key
            if oldestKey.len > 0:
              st.entries.del(oldestKey)
        st.entries[r.key] = r
        result = ok[bool, StoreError](true)
      finally:
        release(st.lock),

    destroy: proc (key: string): Result[bool, StoreError] {.closure.} =
      acquire(st.lock)
      try:
        if st.entries.hasKey(key):
          st.entries.del(key)
          result = ok[bool, StoreError](true)
        else:
          result = ok[bool, StoreError](false)
      finally:
        release(st.lock),

    purge: proc (nowUnix: int64): Result[int, StoreError] {.closure.} =
      acquire(st.lock)
      try:
        result = ok[int, StoreError](purgeExpired(st, nowUnix))
      finally:
        release(st.lock))