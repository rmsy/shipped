# iCloud sync

`ios/Shipped/Services/CloudSync.swift` (#105) syncs the store's synced side with
the user's own iCloud: the CloudKit private database of
`iCloud.me.isaacmoore.shipped`, zone `Shipped`, through Apple's
`CKSyncEngine`. Only the app syncs, on launch, on CloudKit's push, when it
comes to the front and after every change to the store; extensions never
touch CloudKit.

- **Records** (`SyncRecord.swift`): one per day (`Day`), per
  setting or per-org/per-repo group (`Setting`), per linked account
  (`Account`), per pass week (`PassUse`), per dismissal (`Dismissal`), per
  marker (`Marker`) and the repo list (`RepoCatalog`). Each carries its value
  as JSON in the encrypted field `payload`, and `format` (1).
- **Merging** (`Merge.swift`, `SyncReplica.swift`) is pure and
  the same in any order: a day is a union of commits that never lowers a
  count, and added commits never change its close; of two closes, the one
  counted by the later-changed day end (`DayClose.countedBy`, #159) wins,
  with its "met" time; each setting takes its latest change;
  a removed account stays removed; one pass use per week, by the pass's own
  rule (`PassRules.merged`). A record from a
  newer version is left as it is, in iCloud and here.
- **Status** for Settings (#118) and the second device (#106):
  `CloudSyncStatusModel.shared.status`. With iCloud off, restricted or full
  the app works from its own store, and `SyncLedger` sends what changed
  meanwhile once iCloud is back. A different iCloud account than last time
  syncs nothing until `CloudSync.mergeIntoCurrentAccount()`, which the
  second-device flow (#106) and Settings (#406) ask about.
  `CloudSyncStatusModel.hasAnswered`
  turns on once a first sync with an account has fetched and merged what
  iCloud holds (at once for an account this device synced with before), or
  once the status says this device works alone; a new device waits for it
  before showing onboarding.
- **Where it runs**: only in a build signed with the iCloud entitlement,
  never under tests or with `-scene`/`-fixture` (`CloudSync.mayRunHere`).
  Where it doesn't start, nothing else `CloudSync` offers acts either, so
  callers needn't check. Two devices on one account are tested by hand
  (#131).
- **Before launch**, deploy the CloudKit schema from development to
  production in the CloudKit console (#134). Development creates the record
  types the first time a debug build saves them.
