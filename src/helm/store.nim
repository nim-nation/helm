## helm/store — the session store contract.
##
## Core module: std only. The SQLite adapter lives in breeze; helm ships a
## locked in-memory store for tests and single-process deployments.

import std/result

type
  StoreErrorKind* = enum
    seNotFound
    seUnavailable
    seCorrupt
    seTooLarge
    seInvalidConfig

  StoreError* = object
    ## Why a store operation failed. `seNotFound` is an expected outcome.
    kind*: StoreErrorKind
    detail*: string

  SessionRecord* = object
    ## The opaque record a store persists. `key` is already hashed when the
    ## session config asks for it; the store never sees the raw cookie value.
    key*: string
    payload*: string
    createdAt*: int64
    lastSeen*: int64
    expiresAt*: int64

  SessionStore* = ref object
    ## The contract every adapter implements.
    ##
    ## `get` MUST answer `seNotFound` for an expired record; the middleware
    ## trusts the store and does not re-check `expiresAt`. `save` is an
    ## upsert keyed by `key`. `destroy` answers false when the key was
    ## already gone. `purge` deletes records with `expiresAt <= nowUnix`.
    get*: proc (key: string): Result[SessionRecord, StoreError] {.closure.}
    save*: proc (r: SessionRecord): Result[bool, StoreError] {.closure.}
    destroy*: proc (key: string): Result[bool, StoreError] {.closure.}
    purge*: proc (nowUnix: int64): Result[int, StoreError] {.closure.}

func storeError*(kind: StoreErrorKind; detail: string): StoreError =
  StoreError(kind: kind, detail: detail)