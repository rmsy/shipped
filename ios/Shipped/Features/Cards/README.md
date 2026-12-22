# Cards on Today

Paths are from `ios/`. Today shows one card at a time in its slot (see
[Today](../Today/README.md)); these are the first cards (#122).

| Card | Urgency | Shows while |
| --- | --- | --- |
| Commits that didn't count (`UncountedCard`) | attention | the latest notice from the Worker names an email not dismissed (`UncountedCardRule`) |
| GitHub outage (`OutageBannerCard`) | notice | Remote Config's `github_outage` is on |
| A message for every user (`MessageBannerCard`) | notice | Remote Config's `message` holds one not dismissed |

Their shared parts are in `CardParts.swift`: `CardLink` and the row of quiet
choices along a card's foot (`CardActions`, `CardActionButton`). A card's
choice saves straight to the store, which merges it with anything written
elsewhere since (each setting and dismissal keeps its own change time).

## Commits that didn't count

A push from the Worker can carry a notice: commits a linked account
pushed whose author email matches no GitHub account, with a count and up to
three emails (`UncountedNotice`). Ingest keeps the latest in
`DeviceMarkers`, on this device only. The card shows it unless:

- "Don't show again" turned the card off (`UserSettings.uncountedCardOff`);
- "Not my email" dismissed each email it names
  (`UserSettings.uncountedEmailsDismissed`, compared without case);
- the account that pushed was removed;
- a commit from that account arrived later than the notice, by
  `UncountedCardRule.clockMargin` (5 minutes).

When the notice also names an email already dismissed, the title leaves out
the count ("Some commits didn't count"), since the notice doesn't say how many
each email made. Both choices are settings, so they reach the user's other devices through
iCloud, and emails go nowhere else. The phone can't see which email a commit
was made with, so the last rule stands in for "a later commit with that email
counted": a commit only reaches the phone when its author matched, and the
Worker sends a new notice with every push that still has commits that didn't.

## Remote Config

| Key | Type | Meaning |
| --- | --- | --- |
| `github_outage` | Boolean | Show the outage banner. It never changes the lock. |
| `github_outage_text` | JSON | Optional: the banner's text by language, `{"en": "…", "fr": "…"}`. Without the user's language, the app's own text. |
| `message` | JSON | Optional: a message for every user, below. Empty for none. |

```json
{
  "id": "2027-01-news",
  "link": "https://example.com/news",
  "copy": {
    "en": { "title": "…", "text": "…", "linkTitle": "…" },
    "fr": { "title": "…", "text": "…" }
  }
}
```

`link` (https only) and `linkTitle` are optional; without `linkTitle` the link
reads "Learn more". The copy is the user's language ("pt-BR", then "pt"), or
`en`. "Dismiss" hides a message by its `id` for good, on every device
(`SyncedMarkers.dismissedMessages`, as `message.<id>`), so a new message needs
a new `id`. A value that doesn't read as described (bad JSON, an empty title,
a link that isn't https) shows nothing; so does `github_outage` set to anything
but `true` or `false`.

## Trying them

`-scene cards -fixture commitsDidntCount` shows every card Today could pick
from at once, with a sample outage banner and message unless `-remoteFlag`
launch arguments set Remote Config (see [App](../../App/README.md)).
`-scene today -fixture commitsDidntCount` shows the card in Today's slot, and
`-scene today -fixture threeOfFive -remoteFlag github_outage true` the outage
banner there. UI tests are in `ShippedUITests/Cards/`, unit tests in
`ShippedTests/Cards/`.
