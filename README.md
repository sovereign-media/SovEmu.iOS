# SovEmu.iOS

The Apple TV client for [SovEmu](https://github.com/sovereign-media/SovEmu): sign in to a SovEmu
server, pick a system and a game, and play it streamed over WebRTC with a game controller.

**The iPhone and iPad app is paused.** Its code stays in `Apps/Mobile` and its target in
`project.yml`, but CI doesn't build it and changes don't have to keep it building or working,
since there's no device to test it on. Picking it up again starts with building the `SovEmu`
scheme and fixing what has drifted.

Checked out as a submodule of `SovEmu` (unpinned, `branch = main`); it builds on its own.

## Layout

| Path | What |
|---|---|
| `project.yml` | The Xcode project's source of truth (XcodeGen). `SovEmu.xcodeproj` is generated and gitignored. |
| `Packages/SovEmuKit` | Swift 6 package: the gameplay contract's messages (SovEmu's `docs/GAMEPLAY.md`), the API client (Apollo iOS, its operations in `Sources/SovEmuKit/GraphQL/operations.graphql`, generated into `Generated/` from a copy of SovEmu's `schema.graphql`) and models, and the logic the screens draw (the game list's search, filters, sorts and A–Z jump; Home's hero; the start's progress bar; the button-to-frame measurement and the stats rows; several accounts and servers, *Who's watching?*, *Choose a server* and proxy headers), ported from SovEmu.Android's `core` with the same test cases. Its protocol tests check a copy of SovEmu's `SovEmu.Protocol/vectors.json`, as `SovEmu.Protocol`, `SovEmu.Web` and `SovEmu.Android` do. |
| `Packages/Libvpx` | libvpx's VP9 decoder (`Libvpx.xcframework`, fetched by `scripts/fetch-libvpx.sh`) and `AppVp9`, the C over it: the Apple TV app decodes VP9 itself, on up to four threads and in 4:4:4, as the Android app does. Its tests decode real frames on the host. |
| `Apps/Shared` | What both apps draw alike: the player, the stream, controllers, the in-game menu's logic and the screens a TV and a phone share. |
| `Apps/TV` | The Apple TV app (`SovEmuTV`), after SovEmu.Android's TV app: the dock, Home, a system's page and game panel, search, sign-in with several accounts and servers, and the in-game menu. |
| `Apps/Mobile` | Paused: the iPhone and iPad app (`SovEmu`), after the Android app's screens: sign-in; Home, Search, Systems and the account as tabs (a sidebar on an iPad); a system's cover grid and game panel; the player (WebRTC: LiveKit's libwebrtc build, GameController input, touch controller); the screensaver and menu music. |

## Building

You need Xcode 26+ and XcodeGen (`brew install xcodegen`).

```bash
scripts/codegen.sh           # after changing a .graphql document (scripts/sync-schema.sh: a new server schema)
(cd Packages/SovEmuKit && swift test)
scripts/fetch-webrtc.sh      # the pinned WebRTC xcframework, into Packages/WebRTC (gitignored)
scripts/fetch-libvpx.sh      # the pinned libvpx xcframework, into Packages/Libvpx (gitignored)
(cd Packages/Libvpx && swift test)
xcodegen generate
open SovEmu.xcodeproj    # or: xcodebuild -scheme SovEmuTV -destination 'generic/platform=tvOS Simulator' build
```

## Using it

1. First-run setup (the admin account) happens in a browser at the server's address.
2. In the app, enter the server address (for example `http://192.168.1.20:8080`) and sign in:
   *Sign in* opens the server's own sign-in page in the browser; *Sign in with a code* shows one
   (and a QR code) to approve at the server's `/device` page; or use a password, where the server
   allows one. The account's *Sign in a TV* approves a TV's code from the phone.
   iOS asks for local-network access the first time.
3. The server must advertise an address the device can reach (`SOVEMU_ADVERTISE_IP`, the host's
   LAN address), with UDP 50000-50009 open.

**Browsing:**
- **Home:** a hero of featured games, then rows: Continue playing (where you left off, from the
  auto save's picture), Favourites, Systems, Recently added, Top rated, and one per collection.
  The hero moves on every 9 s, stops at the last game and never wraps round, and holds still
  while a panel is open. On the Apple TV it is Sovereign's TV hero: a band with the title, the
  system, the byline and the description at its top, and a ticker at its bottom right (moving
  along it changes game, Select opens its details, and it holds still while it has the focus);
  on an iPhone or iPad, swipe to change and Details opens it. A game's details (the same panel
  as its system page's) open over Home, from the hero and any row's card; a system card opens its
  page. On the Apple TV, Continue playing's cards open it too (the paused iPhone and iPad app
  still opens a panel of where you left off first); Down reads on through the description a
  paragraph at a time, and the first buttons scroll back to the title.
- **The headers:** a system page's name sits in the middle of the space before Sort, Filters and
  Jump, the game count beside them; on the Apple TV it and Search's heading sit on the
  wordmark's line.
- **A system's page:** the covers in a grid, sorted by title (natural order: Mega Man 2 before
  10), recently played, release year, most played, highest rated or age rating (remembered);
  Filters searches titles, makers, genres, series and themes and keeps played or not, favourites,
  a number of players, a least rating, ESRB age ratings, genres, play modes, series and themes
  (each offered only when some game has it); Jump goes to a letter. A game's panel (beside the grid on an iPad, a sheet on an iPhone) shows its artwork and
  video snap, its ESRB rating icon (from the server's decoration set, which an admin may replace), facts (rating out
  of 5, ways to play, series, themes) and description, Continue / Start over or Play, starting from any save by its
  picture, the favourite, its collections, and its soft patch (one button steps through the
  original and each patch).
- **Search** looks across every system: a row per system with a match, the best match's system
  first, each a row of covers as on Home (on the Apple TV).
- **The account tab:** music in the menus (on; it follows the silent switch; the server's tracks,
  streamed from their signed URLs, the app ships none), the screensaver
  (games' video snaps after 3, 5 or 10 minutes without a touch or a button; off by default on an
  iPhone, five minutes on an iPad, and it keeps the screen awake in the menus while it is on),
  *Display filters* (each system's, below), and signing out; CRT scan lines are always drawn over
  the menus. On the Apple TV the dock's account entry opens the **Account** screen, with two
  tabs. *Profile*: the avatar, name and role, *Change user or server* and *Sign out*, beside a
  panel of facts: the account's (member since, games played, last played, saves) and this
  device's (the device, the app's version with its commit, the server, its version and uptime).
  *Settings*: Music, Screensaver, *Controllers* (the in-game menu's Controllers pages outside a
  game, opened on the system last chosen; players chosen there hold in the next game) and
  Display filters.

**Playing:**
- **Starting a game:** a loading bar follows the server's start (`startProgress`, four times a
  second) and never moves back; once the session is ready it says "Connecting", then "Checking
  your connection" while the worker measures the link, then "Starting the game" until the first
  picture arrives, and after 20 s that ☰ opens the menu. The bar sits in the middle over the save
  being continued, the game's picture or its box art, darkened; "Home network" or "Remote" in a
  chip top right, the game's system, title and core bottom left, and a spinner bottom right. Leaving at any point
  stops the session, even one still starting. The picture keeps the console's shape (4:3, or a
  handheld's own) and is framed by its system's decoration when the screen is wider than it.
- **In-game menu:** save to and load from four slots (and the auto save), each with its picture
  and age; change disc; the display filter; turn cheats on and off, add them (Game Genie, Action
  Replay or raw codes) and delete them; controllers; stats; quit.
- **Display filters** (SovEmu's `docs/DISPLAY_FILTERS.md`): Sharp pixels (the default), Smooth,
  Scanlines, CRT, Handheld LCD and Composite, one per system, kept on the server so every client
  draws the same. The picture is drawn with Metal (`MetalVideoView`): each decoded frame goes
  straight to the GPU (a hardware decoder's buffer with no copy, a software decoder's planes
  uploaded as they are), and one pass converts and filters it (`Apps/Shared/Shaders/Filters.metal`,
  SovEmu's `docs/display-filters.glsl` in Metal, compiled when the app runs).
- **Stats** (in-game menu; remembered): the same rows as the other clients (estimated
  button→pixel, measured button→frame, input round trip, network RTT, jitter buffer, decode,
  resolution and fps, bitrate, packets lost, then how the server makes the stream, then the
  Network rows: home or remote, TURN server, transport, path, what was measured at the start,
  the rate it started at and the estimate now), and a graph
  of the last minute's latency. *Measured button→frame* times an input to the first frame shown
  after the worker's ack. The stats go to the server every second either way, from connecting
  (the round trip and the path, while it checks the connection), which lowers the bitrate for a
  device that falls behind.
- **Touch controls** appear when no controller or keyboard is connected, and go and come back as
  they connect and disconnect.

**Controls** (as `docs/CONTROLLERS.md` in SovEmu describes, shared with the web and Android clients):
- **Controllers** (Bluetooth or USB/Lightning) are recognised by model: Xbox, DualSense,
  DualShock 4 and Switch Pro by `productCategory`, anything else by name. Buttons map by
  position by default (bottom face = RetroPad B, right face = A).
- **Players:** each controller is its own player, in the order they connect (a new one takes
  the lowest free player, a disconnected one frees it). The keyboard and the touch controls are
  player 1. On the Apple TV each controller's card on the Controllers page has **Identify**, as
  on Android: it rumbles (GameController's haptics) and blinks its light bar and player lights,
  once for each player number; a controller that can do neither says so. **Check latency**
  times how often the controller reports while its stick or a trigger moves (each report's
  GameController timestamp; Android's `LatencyCheck`, its thresholds and its words), says Good,
  OK or Slow with the longest gap, and says what the numbers can't see; one with no analog stick
  or trigger says it can't be checked, and Back cancels. A card names the controller's kind but
  not how it is connected, which tvOS doesn't say.
- **Remapping:** in-game menu → Controllers (or, on the Apple TV, the Account screen's Settings), one page
  for both, as SovEmu.Android's `ControllerSettings`. Change a device's player (for this
  session), or remap it, through its *System* choice, for **a system** (its buttons by the
  console's own labels: a Mega Drive's A, B, C; in a game it opens on the game's, and every
  system with games is offered) or for **all systems** (the sixteen RetroPad buttons). A save or
  reset on any system's page has a game playing read its own mappings again, so choosing another
  system never changes what the game plays with. The console's pad and your
  controller are drawn side by side, the chosen button lit on both. Pick a button and press the
  input to bind (tap B/○/A or Escape to cancel; hold it to bind that button itself). Mappings
  are saved to your account per controller model and system, so they follow you to the other
  clients; the page says whether yours or a default is in force, and "Reset to defaults"
  removes yours for that scope.
- **Keyboard:** arrows, Z (B), X (A), A (Y), S (X), Q (L), W (R), Enter (Start), Shift (Select);
  Tab fast-forwards, Backspace rewinds, Escape opens the menu.
- **In-game menu:** the ☰ button, Select+Start, Home or Escape. A controller drives it: the
  D-pad moves, the bottom face confirms, the right face goes back.
- **Fast-forward:** hold Select+R. **Rewind:** hold Select+L. (After mapping: the RetroPad
  buttons, wherever they are bound.)
- **Touch controller:** shown when no controller or keyboard is connected.

## Licence

Free software under the [GNU Affero General Public License v3.0 or later](LICENSE)
(`AGPL-3.0-or-later`), as the SovEmu server is. You may use, change and share it; if you give
others a modified version, or run one they use over a network, you must offer them its source.
Its dependencies keep their own licences.
