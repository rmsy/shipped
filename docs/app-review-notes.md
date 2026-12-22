# App Review notes

A first draft for [#55](https://github.com/rmsy/shipped/issues/55), written December 22, 2026 from the code on `main`.
Nobody has followed these steps on a phone yet.
The text under "Notes to paste" is a placeholder until Isaac approves it.

**No credentials here.**
This repo is public.
The demo account's name, password and codes go only into App Store Connect.

## Notes to paste

App Store Connect takes at most [4,000 bytes](https://developer.apple.com/help/app-store-connect/reference/app-review-information/) in Notes.
This text is about 3,500, so what replaces the brackets has about 500.

```text
WHAT IT DOES
Shipped is for people who write code. You pick apps to lock and a daily goal of GitHub commits. The apps stay locked until you reach the goal, then stay open until your day ends (4 AM unless changed).

BEFORE YOU START
- Use a real iPhone or iPad. The lock does not work in the Simulator.
- In Safari, sign in to github.com with the demo account above. When GitHub asks for an authentication code, choose to use a recovery code instead and enter one of these. Each works once: [RECOVERY CODES]
- You do not need to write code. You edit a text file on a web page.

FROM INSTALL TO UNLOCKED
1. The first four screens are a practice run. Nothing is locked yet.
2. Connect GitHub: tap Connect GitHub. On GitHub's page choose the repository [REPO], then authorize Shipped.
3. Daily goal: set 1 commit a day. Sign the promise.
4. Which days count: turn on all seven, so today counts.
5. Allow Screen Time access. Pick one app to lock. Do not pick Safari.
6. Notifications: any choice works.
7. Subscription: keep Yearly, tap "Start my free week" ("Subscribe" if your account already had the trial) and confirm. The sandbox does not charge you.
8. "Go ship." appears. Open the app you picked: it is locked.
9. In Safari, open https://github.com/[ACCOUNT]/[REPO]/edit/main/README.md. Change a word, tap "Commit changes", keep "Commit directly to the main branch" and confirm.
10. Return to Shipped. The commit counts and your app opens. If it has not counted, wait a minute, then leave Shipped and open it again.

LOCK AGAIN
You > Settings > Daily goal: set 2, tap Done.

EMERGENCY PASS
You > Settings > Emergency pass. Press and hold the ring to open everything for one hour without a commit. One pass a week.

SUBSCRIPTION
Yearly has a 7-day free trial. Monthly has no trial. Restore is at the bottom of the subscription screen and in You > Settings > Subscription. If the subscription ends, nothing is locked. It belongs to the Apple Account, and Shipped has no accounts of its own, so there is no demo account with an expired subscription.

SCREEN TIME (FAMILY CONTROLS)
Shipped asks for individual authorization: people lock apps on their own device, for themselves. It is not a parental control app. The picked apps stay on the device, and Apple does not tell Shipped which apps they are. Turning access off in iOS Settings unlocks everything.

NOTIFICATIONS
Every commit, Only big moments, or Never. The app works with any of them. On Never, Shipped only offers one reminder before a free trial ends.

DATA
- GitHub is connected only to read commits. It is not a sign-in to Shipped.
- For each device, our server keeps a random ID, its push token, its notification choice, the commits left today and until when the goal is met.
- For each linked GitHub account, it keeps the ID, the username, keyed hashes of its email addresses and of its access keys, which GitHub installations it can reach, and 7 days of commit details: commit ID, repository, branches, times, and how the commit counts.
- It keeps no code, no commit messages and no GitHub tokens. The first line of a message passes through to the device.
- Goals, history and settings sync through the user's own iCloud.
- Remove a GitHub account in You > Settings > GitHub accounts. That deletes its data from our server.

SERVICES
GitHub (commits), Cloudflare (our server), RevenueCat (subscriptions), Firebase (analytics, performance, remote settings, app verification), Sentry (crash reports).
```

## What has to be true before it is pasted

The text describes 1.0 as planned.
On `main` today these parts of it are not true yet, or not proven:

- **Steps 2 to 4** are placeholder screens until [#110](https://github.com/rmsy/shipped/issues/110) merges.
  Their names here come from its pull request (#525).

- **Step 2, for every reviewer after the first.**
  Connect GitHub always opens the GitHub App's install page.
  What GitHub shows, and whether it comes back to Shipped, when the App is already installed on the account is unchecked ([#249](https://github.com/rmsy/shipped/issues/249)).
  If it doesn't come back, a second reviewer is stuck at step 2.
  Try the step both with and without the App installed on the demo account.

- **The GitHub code.**
  GitHub [may email a code](https://docs.github.com/en/authentication/keeping-your-account-and-data-secure/verifying-new-devices-when-signing-in) to an account without two-factor authentication when it signs in on a new device, and a reviewer can't read that email.
  With two-factor on, it doesn't do that, and a recovery code works in place of the usual one.
  GitHub's code field takes only an authenticator app's code: the recovery code goes on the page behind its recovery link.
  Check that wording on the demo account.

- **Step 8.**
  The shield shows only "Shipped" and "Re-check" until [#100](https://github.com/rmsy/shipped/issues/100).

- **Step 10** needs the v1 Worker in production ([#133](https://github.com/rmsy/shipped/issues/133)).
  How fast a commit arrives is unmeasured ([#78](https://github.com/rmsy/shipped/issues/78)), so the text gives the way round a late one: a catch-up runs when Shipped opens, at most once a minute.

- **Notifications.**
  The choices save, but no commit notification is sent until [#93](https://github.com/rmsy/shipped/issues/93) and [#121](https://github.com/rmsy/shipped/issues/121).

- **Subscription.**
  The products, the trial and RevenueCat's key are [#51](https://github.com/rmsy/shipped/issues/51).
  Without the key the app buys through StoreKit alone: take RevenueCat out of "Services" if 1.0 ships that way.

- **Data.**
  This list has to match the App Privacy answers ([#44](https://github.com/rmsy/shipped/issues/44)) and the privacy page ([#42](https://github.com/rmsy/shipped/issues/42)).
  Deleted rows can still be restored from Cloudflare's database history for a while; whether to say so is [#440](https://github.com/rmsy/shipped/issues/440).

## Why some steps are there

- **All seven days (step 4).**
  Onboarding starts with Monday to Friday, so on a weekend nothing would lock.

- **A goal of 1 (step 3).**
  The step starts at 5.

- **The default branch (step 9).**
  Only commits that land on the default branch count to start with, so a commit to a new branch would not unlock anything.
  The link assumes that branch is called `main`.

- **Connect before committing.**
  A commit counts only if its account was linked when the commit arrived, so an earlier reviewer's commit doesn't unlock the app for the next one.
  Two reviewers connected at the same time do unlock each other.

- **No expired account.**
  Apple [asks for one](https://developer.apple.com/help/app-review/before-submitting-for-review/complete-review/) from apps with subscriptions, so the text says why there is none.

## A guideline to be ready for

[Guideline 4.10](https://developer.apple.com/app-store/review/guidelines/) says an app may not charge for Apple's own technologies, and it names the Screen Time APIs.
If a reviewer raises it, the answer is that the subscription pays for Shipped's own work: counting commits from GitHub as they arrive, the goal, streaks and history.
The text to paste doesn't bring it up.
