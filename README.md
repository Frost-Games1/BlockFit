# Block Fit

iPhone app that reads an 8x8 block puzzle game off the screen and shows the best next move in a small floating window.

Every upload builds the app and saves it in the **download** branch as `BlockFit.ipa`. Install it from a PC with Sideloadly or AltStore.

- `Core` reads the board and picks moves
- `Broadcast` gets the screen from iPhone. Pictures are read and thrown away, never saved or sent anywhere
- `App` is the app and the floating window
- `tests` plays whole games to check the hints
