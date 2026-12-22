# Shared store

**One shared store** (`SharedStore`, #94) holds everything the app and its extensions share, in the app group: one file per value and per day, synced and device-only data in separate folders.
Read it freely; change it only with `write` or `update`, which hold a lock across processes.
Day records are add-only.
Its `didChange` notification reaches every process.
The app reads it through `StoreSource`.
