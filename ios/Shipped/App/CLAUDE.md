# App shell

**App shell (#88).**
`ios/Shipped/App/` decides what shows first, owns the tabs and `Route`s, and gives screens `AppModel` through the environment.
Each screen has a stub at `ios/Shipped/Features/<Feature>/` naming its ticket, and opens alone with `-scene <name> -fixture <name>` in a debug build.
See `ios/Shipped/App/README.md`.
