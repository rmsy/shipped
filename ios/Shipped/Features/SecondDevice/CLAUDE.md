# Second device

**Second device (#106).**
`Features/SecondDevice/` welcomes back a device that finds an account from iCloud, runs onboarding's Screen Time and apps steps there, then finishes setup; "Start fresh instead" sets the synced start-fresh marker and runs onboarding from the goal.
The shell wraps onboarding in `ICloudWait`, which waits up to 5 seconds for iCloud's first answer (`AppModel.ICloudSync.hasAnswered`).
See `ios/Shipped/Features/SecondDevice/README.md`.
