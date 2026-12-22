# Block Fit

iPhone app that reads an 8x8 block puzzle game off the screen and shows the best next move in a small floating window.

Every upload builds the app: open **Actions**, pick the latest run, and download either **BlockFit** file. The zip holds `BlockFit.ipa`, which you install from a PC with Sideloadly or AltStore.

- `Core` reads the board and picks moves
- `Broadcast` gets the screen from iPhone. Pictures are read and thrown away, never saved or sent anywhere
- `App` is the app and the floating window
- `tests` plays 300 games to check the hints
