# iCloud sync

**iCloud sync** (#105): the app alone (`Services/CloudSync.swift`, Apple's `CKSyncEngine`) syncs the store's synced side with the user's CloudKit private database, one record per day, setting, account, pass use and dismissal.
Records and merge rules live in `ios/Shared/Sync/` and are pure: a merge never drops a commit or lowers a count, each setting takes its latest change.
Extensions never touch CloudKit.
See `ios/Shared/Sync/README.md`.
