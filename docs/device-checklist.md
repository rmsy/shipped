# Device checklist

What only a real phone can show, run on the release candidate before each release.

A first draft for [#134](https://github.com/rmsy/shipped/issues/134), written December 22, 2026 from the code on `main`.
Nobody has run it yet, so the times are guesses.

- **Open (#n)**: nobody knows yet what should happen; that check decides it.
  Write down what you see.

- **Waits (#n)**: not built on `main` yet; skip it until that ticket merges.

Write the result, the build number and the iOS version on the release's issue (#134 for 1.0).
Each failure gets its own issue.

## Before you start

- Do "Before the release" at the end first: a TestFlight build talks to the production Worker and the production iCloud database.

- Install the release candidate from TestFlight (`bundle exec fastlane beta`).
  A build from Xcode doesn't count: shields and pushes can behave differently.

- Have a second device or a computer, and a test repo with the Shipped GitHub App on it.
  "Push a commit" below means this, on the repo's default branch:

  ```bash
  git commit --allow-empty -m "Device checklist" && git push
  ```

- Sign in to a Sandbox Apple Account: sign out of Media & Purchases, then sign in under Settings › Developer ([Apple's steps](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testing-subscriptions-and-in-app-purchases-in-testflight/)).
  Clear its purchase history in App Store Connect if it has had the free trial before.

- To see onboarding again on a phone that already had Shipped, remove every GitHub account in Settings › GitHub accounts, then delete the app.
  Otherwise iCloud brings the accounts back and Shipped opens on "Welcome back."
  Removing an account removes it on your other devices too.

- Turn on every day in Settings › Days, so today and tomorrow both count, and have this week's emergency pass unused.

- Two devices ([#131](https://github.com/rmsy/shipped/issues/131)) and the iPad ([#57](https://github.com/rmsy/shipped/issues/57)) keep their own lists.

## 1. Set up (10 minutes)

1. **Connect GitHub.**
   Waits (#110): steps 5 to 8 are placeholders, so connect from the "GitHub isn't connected." screen after setup.
   - Should happen: GitHub's page comes back to Shipped by itself.
   - Try it once with the GitHub App already installed on the account.
     Open (#249).

2. **Screen Time prompt.**
   Decline Apple's prompt, then tap Try again and allow it.
   - Should happen: declined, it says "Screen Time access is off." and doesn't go on.
     Allowed, it goes on by itself.

3. **The picker.**
   Pick one app, one category without that app in it, and one website.
   - Should happen: the step finishes.
     Nothing locks yet.

4. **Notifications.**
   Choose Never.
   - Should happen: iOS asks nothing.

5. **Subscription.**
   Tap Restore, then buy Yearly.
   - Should happen: Restore says "No subscription to restore."
     The purchase shows Apple's sandbox sheet and the 7-day trial, then "Get your trial reminder?".
     Tap Allow notifications: iOS asks, and "Go ship." shows.

6. **Widgets.**
   Add a Lock Screen widget and the Home Screen Today and This week widgets.
   - Should happen: each shows today's count.

## 2. The shield (5 minutes)

1. **An app, a category, a website.**
   Open the picked app, an app in the picked category, and the picked website in Safari.
   - Should happen: all three are shielded, and Shipped itself opens.
   - What the shield says, on black in light and dark alike: the commits left, today's count of the goal, and Close.

2. **Other browsers.**
   Open the website in Chrome, in Firefox and in a link inside another app.
   - Open (#81).

3. **The shield's button, goal not met.**
   - Should happen: the app closes, it is still shielded when opened again, and nothing says it checked.
     The same in Airplane Mode, at once.

4. **The shield's button, goal met but the phone not told.**
   Swipe Shipped away, push the commit that meets the goal, wait a minute, then press the button.
   - Should happen: the app opens.
     Open (#81).
     The button can ask the Worker only until the App Check token Shipped last saved expires: after that the app stays locked until Shipped is opened (see "App Check for the shield's button" in [`ios/Shared/Backend/README.md`](../ios/Shared/Backend/README.md)).

5. **VoiceOver.**
   Turn it on and go through the shield and each widget.
   - Should happen: each reads in a sensible order, count and goal included.

## 3. Commits unlock (20 minutes)

Do the nine cases in this table.
Before each, raise Settings › Daily goal to one more than today's count.

- Should happen on Done, each time: the page warned "Saving locks your apps again.", and the picked app is shielded.
  This is also the check for a goal raised after it was met.

Then put Shipped in that state, push one commit, and open the picked app without opening Shipped.

| Notifications    | Shipped open | In the background | Swiped away |
| ---------------- | ------------ | ----------------- | ----------- |
| Every commit     | Unlocks      | Unlocks           | Open (#78)  |
| Only big moments | Unlocks      | Unlocks           | Open (#78)  |
| Never            | Unlocks      | Unlocks           | Open (#78)  |

- Write down the seconds from `git push` to unlocked.

- After two minutes with no unlock, write that down and open Shipped.
  Should happen: it catches up and the app opens.

- A late or missing push in the background is not a failure by itself.
  Every push is silent on `main`, and Apple [promises no delivery](https://developer.apple.com/documentation/usernotifications/pushing-background-updates-to-your-app) and advises two or three an hour, so nine in a row may be held back.
  Repeat a missed case an hour later.

- What is shown: Every commit gives one notification per commit, Only big moments one when the goal is met, Never none.
  Nothing comes after the goal is met.
  Waits (#93, #121).

- The widgets follow the count.
  Tapping Today's opens Today, and This week opens History.
  Open (#477).

## 4. Days and settings (10 minutes)

Start with the goal not met.

1. **A day off.**
   In Settings › Days, turn today off.
   - Should happen: the picked app opens and Today says "Day off."
     Turn today back on: the page warns, and the app locks.

2. **Airplane mode.**
   Turn it on, push the commit that meets the goal from the other device, and open the picked app, then Shipped.
   - Should happen: the app stays locked, and Shipped opens with the old count and no error.
     Turn it off, leave Shipped and open it again: the commit counts and the app opens.

3. **Screen Time turned off.**
   Raise the goal so the app is locked, then turn off Shipped's Screen Time access in iOS Settings.
   - Should happen: the app opens, and Shipped says "Screen Time access is off." within about ten seconds.
     If it doesn't, close Shipped and open it again, and write that down: iOS may tell a running app that access is still on.
     Tap Turn it back on and allow it: the app locks.

4. **Notifications turned off.**
   Choose Every commit, then turn off Shipped's notifications in iOS Settings.
   - Should happen: Settings › Notifications still says Every commit, with a note that this iPhone won't get notifications.
     A commit still counts.

5. **GitHub access revoked.**
   With the goal not met, on github.com, under Settings › Applications › Authorized GitHub Apps, revoke Shipped.
   - Should happen: the app stays locked and Shipped says "Reconnect GitHub."
     The button there brings the tabs back.
   - On iOS 26.5 and later the shield's own button says "Reconnect GitHub" and should open Shipped.
     On older iOS it says "Close" and closes the app.
     Open (#80).

## 5. The emergency pass (2 minutes, then an hour)

1. **Use it** with the goal not met: Settings › Emergency pass, press and hold the ring.
   - Should happen: the picked app opens.
     The Live Activity shows on the Lock Screen and in the Dynamic Island, with the time apps lock again.

2. **An hour later**, before opening Shipped, open the picked app.
   - Should happen: it is shielded again within about a minute of the time shown.
   - The Live Activity says "Pass ended" and stays until the Emergency pass screen is opened.
     Leaving by itself waits (#281).
   - Settings › Emergency pass says when the next one comes.

## 6. The subscription ends (5 minutes, then up to an hour)

Do this after the pass has ended, since both open the apps.

1. **Cancel** in Settings › Developer › Sandbox Account › Manage, with the goal not met.
   A sandbox year [lasts an hour](https://developer.apple.com/help/app-store-connect/test-in-app-purchases/manage-sandbox-apple-account-settings/) unless you changed the renewal speed.
   - Should happen: nothing changes until the period ends.

2. **Once it has ended**, open Shipped, then the picked app.
   - Should happen: Shipped says "Your subscription ended." in place of the tabs, and the app is open.
     The app may stay locked until Shipped has been opened: only the app reads the subscription.

3. **Subscribe again**, then tap Restore in Settings › Subscription.
   - Should happen: the tabs come back, the app locks, and Restore reports no error.

## 7. Overnight (2 minutes the next morning)

1. Go to bed with the goal met and the picked app open.
   In the morning, after the day end (4:00 AM unless changed) and before opening Shipped, open the picked app.
   - Should happen: it is shielded.
     How late iOS can be is open (#81).

2. Open Shipped.
   - Should happen: today starts at 0 and the streak counts yesterday.

## 8. A new phone (only when there is one to restore)

Restore an iCloud backup of a phone with Shipped set up, then open Shipped.

- Should happen: nothing is locked, and Shipped asks for what is missing: Screen Time access and the apps to lock.

- Open (#203): the old picks may still read as fine while locking nothing, and then Shipped says "locked" and doesn't ask.

- Goal, streak and history are there from iCloud.

## Open checks this list waits for

When one closes, put its answer in the items above and its limit under "Known limits".

| Check                                              | What it decides                                                                                            | Known so far                                                                                                                      |
| -------------------------------------------------- | ---------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------- |
| [#78](https://github.com/rmsy/shipped/issues/78)   | Whether a visible notification can unlock while Shipped is swiped away, and how often silent pushes arrive | Nothing measured                                                                                                                  |
| [#80](https://github.com/rmsy/shipped/issues/80)   | How the reconnect shield's button opens Shipped                                                            | Built on the response iOS 26.5 added, unchecked on a phone. Older iOS only closes the app ([findings](findings/shield-button.md)) |
| [#81](https://github.com/rmsy/shipped/issues/81)   | The day end's timing, the shield's button on a TestFlight build, and which browsers honour website shields | Nothing measured                                                                                                                  |
| [#131](https://github.com/rmsy/shipped/issues/131) | Two devices on one iCloud account                                                                          | Nothing run. It keeps its own list, so no two-device step is here                                                                 |

## Known limits

- **The trial reminder can't be seen in the sandbox.**
  It comes two days before the trial ends, and a sandbox or TestFlight trial is a day or less, so none is scheduled.
  Only its permission step is checked here.
  The first real yearly purchase is the first real test.

- **A pass used on one device** locks the other late, the next time Shipped or a push runs there (#281).

## Before the release

Not tests.
Only Isaac does these, in this order, before running the list.

1. **Release the Worker** ([#133](https://github.com/rmsy/shipped/issues/133)): staging first, then production, by "Releasing to production" in [`worker/README.md`](../worker/README.md).
   The smoke script has to pass on production.

2. **Deploy the CloudKit schema** from development to production in the CloudKit console, for `iCloud.me.isaacmoore.shipped`.
   Development only knows the record types a Debug build has saved, so check that all seven are there first: `Day`, `Setting`, `Account`, `PassUse`, `Dismissal`, `Marker` and `RepoCatalog`.

3. **Set the Remote Config keys** in the Firebase console: `github_outage` to false, `github_outage_text` and `message` to empty.

4. **Check App Check.**
   The Worker already refuses app calls without it, and the smoke script proves that.
   In the Firebase console, check that the app uses App Attest, and delete the debug tokens nobody uses: they work on production too.
   Its token time to live is also the longest the shield's button can still check for commits after Shipped last ran ([`ios/Shared/Backend/README.md`](../ios/Shared/Backend/README.md)).

5. **Check the subscription** ([#51](https://github.com/rmsy/shipped/issues/51)): both products, the yearly trial and the billing grace period are on in App Store Connect, and RevenueCat's public key is in the app, or left out on purpose.
