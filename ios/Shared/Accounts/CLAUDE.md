# Accounts

**Linked accounts (#102)** (`ios/Shared/Accounts/`).
"Connect GitHub" (`GitHubConnect`) installs the GitHub App, runs Shipped's own PKCE sign-in and links the account with the Worker.
Its link key is a synchronisable keychain item, so iCloud Keychain carries it to the user's other devices; the GitHub token stays on the device that signed in; the account itself is in the synced settings.
`PushRegistration` registers the device with every key it holds whenever they, the push token or the push environment (read from the provisioning profile) change, and refreshes accounts about daily.
GitHub is never the user's identity.
See `ios/Shared/Accounts/README.md`.
