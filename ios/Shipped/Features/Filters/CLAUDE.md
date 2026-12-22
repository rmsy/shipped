# What counts

- Every change goes through `CountsEditor.request`, never straight to `changeSettings`: it asks first when saving would lock apps that are open now.

- Never keep a repo switch that equals its org's, and never drop a setting's key.
  A repo with no switch of its own follows its org, and a setting taken away stays with no value and its time, so iCloud carries that to the user's other devices (`CountsChange`).
