# Help and feedback

Paths are from `ios/`.

Help and feedback (#67) opens from Settings' last row. The screen isn't
drawn on the boards, so it takes Settings' list:

- **Send feedback** opens Apple's mail sheet (`MailComposer`) to the
  support address, with the subject "Shipped feedback" and a body that
  leaves room to write, then the details under a `--` line.
- **Support page** opens the support page in the browser.
- **Suggest a better translation** shows only when the app isn't showing
  English (`HelpScreen.isEnglish`, from the bundle's preferred
  localization). It writes the same email with the locale in the subject:
  "Shipped translation (de_DE)".

With no mail account on the phone (`MFMailComposeViewController.canSendMail()`
says no), or when the mail sheet fails, a page (`HelpCopyPage`) shows the
address and the details, each with a button that copies it. "Copy details"
copies the subject too, so a pasted message still says what it is about.

## The details

`FeedbackDetails` builds the block from the model's whole snapshot plus
the app and phone facts (`FeedbackDetails.Context.current`): app version
and build, iOS version, device model identifier ("iPhone17,1"), locale,
the app's language, goal, day end (24-hour), the days that count, the
branch rule, the notification choice, the number of linked accounts (and
how many need reconnecting) and whether Screen Time is allowed.

It names only kinds and counts. It never carries a token, link key,
account or repo name, email address or commit message:
`FeedbackDetailsTests` hands it a snapshot full of them and checks that
none reaches the details, the body or the copied text. The lines are in
English whatever the app's language, since support reads them.

## Placeholders

`HelpLinks` holds the support address (`support@example.com`, which goes
nowhere) and the support page (the Worker's landing page) until #42 gives
the real ones.

## Scenes

Help's scenes say the phone has no mail, so "Send feedback" opens the copy
page on every simulator: `help` (English), `helpTranslation` (German, with
the translation row) and `helpCopy` (the copy page alone).

Tests: `ShippedTests/Help/` (the details and the message),
`ShippedUITests/Help/` (the rows, the copy page, the way in from Settings).
