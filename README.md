# Ghost

A small Electron app for setting a fixed phone location or following a road route over USB or Wi-Fi. Search for a
place, drop a pin, or enter coordinates, then explicitly apply it to your selected
phone. Windows and macOS share one interface and use the appropriate iPhone or
Android adapter.

Current version: **0.2.4**: routes drive at each street's speed and stop at stop signs and lights, and the
Ghost iPhone app (get it from the **iPhone app** button in the Mac app) sets the location with no computer connected. See [CHANGELOG.md](CHANGELOG.md).

![Ghost following an example road route in Chicago](docs/images/ghost-route.png)

*Route mode in the actual interface, using an example phone and sample Chicago route.*

## Download and install

Get [Ghost 0.2.4 for Mac](https://github.com/sportfrenz/ghost-location/releases/tag/v0.2.4):

- Mac with an Apple chip (M1 or newer): `Ghost-0.2.4-mac-arm64.dmg`
- Mac with an Intel processor: `Ghost-0.2.4-mac-x64.dmg`

Not sure which? Click the Apple menu → **About This Mac**: it says "Chip: Apple M…" or "Processor: … Intel".
A Windows installer for 0.2.4 isn't built yet; use [0.1.7 from the original project](https://github.com/Blueturboguy07/ghost-location/releases/tag/v0.1.7) or build from source.
Follow the [setup guide](SETUP.md) for Mac → iPhone, Windows → iPhone, Mac → Android, or Windows → Android, or use [Publik's guided install](https://publikhq.com/ghost/install).

The downloads include the phone runtimes. No programming tools or Ghost account are needed. These early releases are unsigned; the guide explains opening them and the limits of current device testing.

## Features


- Road routes through up to 12 stops with realistic driving: each street's typical speed, slowing for turns, stopping at stop signs and traffic lights, smooth acceleration and braking. One-second updates, Pause and Resume.
- A Ghost iPhone app that sets the location from the phone itself, without a computer connected. Get it from the **iPhone app** button in the Mac app. See [Use it without a computer](#use-it-without-a-computer-iphone).
- Interactive map, manual place search, draggable pin, and latitude/longitude input.
- First-run Mac/Windows and iPhone/Android survey with a checklist tailored to all four USB configurations.
- Saved places and recent selections stored locally.
- A one-click USB → Wi-Fi handoff keeps the current location and resumes routes. Ghost offers it after a working USB session when the computer has Wi-Fi. Android 11+ also supports cable-free pairing.
- iPhone location simulation through a bundled pymobiledevice3 sidecar.
- Android location simulation through bundled ADB and Appium Settings.
- Ongoing fixed-location updates and same-phone reconnection while Ghost stays open.
- Automatic stale recovery-record cleanup when a different usable USB phone appears.
- Explicit restoration, normal-quit cleanup, and a persisted recovery journal.
- Honest disconnected/error states: lost connectivity never means “restored”.
- No account, telemetry, analytics, or cloud location history.

## Development

Use Node.js 24 LTS and npm. Python 3.12 or 3.13 is needed only to **build** the iPhone
runtime. End users of a complete packaged release do not install Python, Node.js,
Android Studio, or Appium Server.

```sh
npm ci
npm run runtime:prepare
npm run dev
```

`GHOST_BUILD_PYTHON` can point to a specific Python executable. A runtime build can
download public Python packages, Apple-device support dependencies, Google's
platform tools, and the Android helper. Driver installation and changes to phone
settings are performed through the setup flow, not by the build scripts.

For a browser-only interface preview: `npm run preview`. Hardware controls are only
available inside Electron. For a production renderer inside Electron: `npm start`.

## Device setup

On first launch, choose the computer and phone you use. Ghost saves that choice
locally and shows only the relevant setup checklist. Open **Setup** in the toolbar
or **Change** in Settings to review or switch configurations later.

**iPhone (initial target: iOS 17.4+):** connect with a USB data cable, unlock and
trust the computer, enable Developer Mode in Settings → Privacy & Security, and
restart when requested. Use Ghost's Prepare action to mount the developer support
image. Initial preparation requires internet and can take a few minutes. Windows
also needs Apple's USB services/drivers (upstream recommends Microsoft Store
iTunes). The application does not remove passcodes or change Find My settings.

**Android (8.0+):** enable Developer options and USB debugging, connect a USB data
cable, and approve the computer's RSA prompt. Ghost's explicit Prepare action
installs Appium Settings, grants location access, and selects it as the mock-location
provider. Follow any additional device-specific prompts. Some Windows phones need
the manufacturer's ADB USB driver. No root is required by this approach.

## Session behavior

Selecting a map pin only changes the preview. **Set location** starts or updates a
fixed location on the selected phone. Only one unresolved phone session is
kept at a time. When an unknown, waiting, or error recovery record belongs to a
different phone and Ghost discovers another usable USB phone, Ghost automatically
discards the old record so the newly connected phone can be prepared or have a
location set.
Active, applying, reconnecting, and stopping sessions remain protected from this
automatic cleanup.

On iPhone, the sidecar reasserts the selected coordinates on a one-second loop.
Each DVT location command is awaited before Ghost records its acknowledgement.
Fresh acknowledgements also keep the selected USB connection ready during
discovery polling, so a transient discovery miss does not gray out a healthy
session. On Android, the on-phone helper emits timestamped mock fixes every two
seconds; the desktop checks the helper's reported coordinates.

The interface distinguishes command acknowledgements from helper readbacks.
An iOS acknowledgement confirms the developer command, and an Android readback
confirms the helper's coordinates. Neither proves a fresh GPS reading in a phone
app. The Android receiver does not expose the fix timestamp to the desktop.
Verify the result in the intended phone app.

**Restore** stops the Android mock service or sends the iOS clear-location command.
The iOS clear API does not return an independent real-GPS measurement; cached
locations in other apps can take time to update. Normal quit attempts restoration
by default. If that fails, Ghost offers to keep the app open or quit with an
unresolved session saved for recovery.

If the phone disconnects during a live session, Ghost waits and automatically reconnects
the **same phone and applied target** when it becomes available again, while the
same Ghost process remains open. Selecting another pin still changes only the
preview; use **Update location** to apply that target. You can also use **Retry
location** or **Reconnect & set location** on the same phone after a connection
failure. While the previous session is active, applying, reconnecting, or stopping,
a different phone remains blocked.

If that previous session is already unresolved as unknown, waiting, or error,
connecting a different usable USB phone automatically removes the old recovery
record instead. This does not send **Restore** to the old phone. Because the old
phone is absent or cannot be verified, it may retain its last simulated location
until it is restarted or restored separately.

**Restore** cancels automatic reconnection, including while the cable is absent.
If reconnection is already in progress, Ghost waits for that bounded operation
before clearing the simulation. An unplugged phone must reconnect before Ghost
can send the clear command.

USB unplug, laptop sleep, force-quit, and a crashed helper cannot guarantee immediate
restoration. Android's upstream helper can keep supplying its last coordinates
without the cable. After Ghost restarts, continuing or clearing a saved session on
the same phone requires a manual **Retry location** or **Restore**; it is never
automatically resumed on startup. A different usable phone instead triggers the
unresolved-record cleanup described above.
An iPhone restart is a further recovery step if its developer simulation becomes
stuck.

## Route playback

Choose **Route**, select a start using search, coordinates, or a map pin, and click
**Add selected pin to route**. Repeat for the destination and any intermediate
stops, in order. **Plan road route** previews the driving route. **Start route**
moves the selected phone to the first road point and begins playback.

Ghost uses the open-source [OSRM](https://github.com/Project-OSRM/osrm-backend)
routing service with OpenStreetMap roads. Pins snap to roads within 1 km; if no
connected driving route exists, planning fails instead of drawing a straight line.
Speed follows each street's typical speed from OSRM (kept between 10 and 90 mph), so side
streets run slower than main roads. Ghost slows to about 12 mph for turns (less for sharp turns
and U-turns), comes to a full stop at stop signs for 2–4 seconds, and at traffic lights either
drives through (about half the time) or waits 5–40 seconds. Stop signs and lights come from
OpenStreetMap through the public Overpass API. That lookup is best effort: if Overpass is busy,
or the trip spans more than about 0.3° (roughly 20 miles), the route still plays at street speeds
and the planner shows "stop signs unavailable". Each block varies slightly so no two drives match. Location commands run every second in the desktop
backend, including while the window is minimized. The blue dot shows the last
sent point, not an independently measured phone position. Android reuses Appium
Settings' immediate update on each new target; its idle heartbeat remains two seconds.

**Pause** holds the last point. **Resume** continues from there. Arrival holds the
exact destination; **Restore real location** stops simulation. Disconnect and sleep
pause motion. Reconnection holds the last attempted point on the same phone until
you press Resume. Slow commands or scheduling stalls pause rather than building a
backlog or jumping ahead. Timings depend on the operating system and connection latency;
the app does not guarantee that every phone app consumes each fix.

Route geometry and progress stay in memory. Restarting Ghost does not resume a
route; it keeps the existing recovery record for Retry or Restore. Restore before
editing an active route or changing phones.

## Use it without a computer (iPhone)

The Ghost iPhone app changes your location from the phone itself, so the computer is
only needed once for setup. Everything starts in the Mac app: click **iPhone app** in the
toolbar and follow the four steps there.

1. **Save the iPhone app.** The Mac app saves `Ghost.ipa` for you. (On Windows, Ghost opens
   the release page instead; download `Ghost.ipa` there.) Apple doesn't allow apps like
   this on the App Store, so you install it yourself.
2. **Install it with [Sideloadly](https://sideloadly.io)** (free, Mac or Windows). It signs the
   app with your own Apple Account and installs it over the cable. Open Sideloadly with the
   iPhone plugged in and unlocked, drag in `Ghost.ipa`, enter your Apple Account email and
   click **Start**. Then on the iPhone, trust your Apple Account under
   **Settings → General → VPN & Device Management** and turn on Developer Mode under
   **Settings → Privacy & Security** (the phone restarts; confirm when asked).
   [AltStore](https://altstore.io) works too. [SideStore](https://sidestore.io) renews the app
   from the phone with no computer, but its Apple Account sign-in has been failing lately
   (ADI and 401 errors). Developers can also build and run the app from Xcode.
3. **Create a pairing file.** Connect the iPhone by cable, choose it in Ghost's Phone menu,
   and click **Create pairing file**. AirDrop the file to the iPhone (it saves to Files),
   then tap **Import pairing file** in the Ghost iPhone app.
4. **Turn on LocalDevVPN.** Install the free LocalDevVPN app from the App Store and turn it
   on. Make sure the iPhone is joined to a Wi-Fi network (any network or hotspot; it doesn't
   have to be the Mac's). Unplug the cable, tap the map in Ghost and choose **Set location**.

The iPhone app has place search, multi-stop routes with the same realistic driving as the
Mac app, saved places, and keeps running in the background. It works like getblurme.com:
LocalDevVPN lets the phone reach its own developer services, and the
[idevice](https://github.com/jkcoxson/idevice) library sends the location.

Limits:
- A free Apple Account install lasts 7 days; plug in and install it again with Sideloadly.
- If Sideloadly says the development certificate limit is reached and asks to revoke a
  certificate, choose **Yes**. A free Apple Account can only hold a few certificates; the one
  it revokes usually came from Xcode, SideStore or another tool. Apps already installed keep
  working until their 7 days are up. Stick to one install method, or the tools keep revoking
  each other's certificates.
- After the iPhone restarts, repeat step 3.
- Setting a location needs the iPhone joined to a Wi-Fi network: iOS refuses the connection on
  cellular alone, even with Wi-Fi switched on. A location you set stays after Wi-Fi goes off.
  If the connection drops, Ghost holds the route and carries on once it's back on Wi-Fi.
- After switching Wi-Fi networks, turn LocalDevVPN off and on.
- The pairing file gives developer access to the phone. Don't share it.
- "Broken pipe" in the iPhone app means the pairing file was made by Ghost 0.2.1 or older. Create a new one with 0.2.2 or later and import it.
- Tested on an iPhone 19,2 with iOS 27.0.1, installed from Xcode. Sideloading apps and iOS 26.3
  or older haven't been tested yet. Please report what you find.

Developers can build the app themselves: `ios/scripts/build-ipa.sh` makes the unsigned
`Ghost.ipa`, or open `ios/GhostCompanion.xcodeproj` in Xcode and run it directly. See
[ios/README.md](ios/README.md).

## Maps, search, and privacy

Search sends your submitted text to the configured Photon provider. Viewing the map
requests tiles from OpenStreetMap. Device identifiers and saved/session coordinates
stay in the local application settings file. Planning a route sends the chosen
stop coordinates (without device identifiers) to the public OSRM service, and the route's
bounding box to a public Overpass server to look up stop signs and lights. Route
playback itself makes no routing-service requests. Search is rate-limited and cached for
the running app; there is no autocomplete, background geocoding, or offline tile
download. Pin and coordinate selection remain available if search fails.

The default Photon public demo is appropriate only for moderate use and has no
availability guarantee. Change the HTTPS Photon API endpoint in Settings for a
larger public deployment. See THIRD_PARTY_NOTICES.md.

The OSRM demo service is for reasonable noncommercial use, capped at one request
per second, with no uptime guarantee. Ghost requests it only on **Plan road route**.
See [OSRM's demo policy](https://github.com/Project-OSRM/osrm-backend/wiki/Demo-server).
A larger public deployment needs its own routing service instead of relying on the demo.

## Build installers

```sh
npm test
npm run build
npm run runtime:prepare
npm run pack
npm run dist
```

Build on each target operating system. macOS Apple Silicon, macOS Intel and Windows
x64 use matching Python sidecars and ADB resources. Windows ARM is not a supported
release target yet. The packaging check refuses to produce an app with missing
device runtimes. Release installers are unsigned. Signing/notarization credentials are required
for a trusted macOS launch and a recognized Windows publisher.
No publishing or repository upload is performed by these commands.

For v0.2.4, a macOS arm64 build produces `Ghost-0.2.4-mac-arm64.dmg` and
`Ghost-0.2.4-mac-arm64.zip` in `release/`, and an Intel build produces the same with `x64`.

An Apple-chip Mac can build the Intel version through Rosetta, using an Intel Node
([nodejs.org](https://nodejs.org) `darwin-x64`) and an Intel-capable Python (python.org's
universal installer provides `python3.13-intel64`) in a separate checkout:

```sh
export PATH=/path/to/node-darwin-x64/bin:$PATH
arch -x86_64 npm ci
GHOST_BUILD_PYTHON=/usr/local/bin/python3.13-intel64 arch -x86_64 npm run runtime:prepare
CSC_IDENTITY_AUTO_DISCOVERY=false arch -x86_64 npm run dist -- --publish never --x64
```

### Native CI builds

`.github/workflows/build.yml` defines separate native jobs for Windows x64
(`windows-2025`), macOS Apple Silicon (`macos-15`), and macOS Intel
(`macos-15-intel`). Each uses pinned Node.js 24.18.0 and Python 3.12.10, installs
the npm lockfile with `npm ci`, builds both phone runtimes, runs tests, and produces
unsigned installers. Action implementations are pinned to commit hashes.
The Python pin is the latest 3.12 build available for these macOS/Windows targets
in GitHub's `actions/python-versions` manifest; newer 3.12 entries there are Linux-only.

The prepack check verifies executable CPU types, the actual iOS executable and
Python bundle, Android helper version/checksum, ADB files/checksums, license notices,
and device-free launch smoke checks. Native target matching is required because
electron-builder's `${platform}` resource macro resolves to `darwin` or `win32`
from its build host. Cross-platform packaging and Windows ARM are excluded.

CI uploads installers and provenance as workflow artifacts only; it does not
publish a GitHub release, upload to a store, or use signing credentials. Passing
CI does not verify real phones. Complete the hardware test matrix before claiming
phone/OS compatibility.

## Validation

`npm test` checks USB filtering, exact-device targeting, argument handling,
adapter failures, acknowledgement handling, fixed-target refresh, same-process
reconnection, cancellation, persisted crash recovery, concurrency,
search validation, saved settings, route interpolation, one-second scheduling,
pause/resume, arrival, slow transport, and cancellation during an in-flight update. Sidecar-specific Python tests are in
`sidecar/` where applicable. See docs/hardware-test-matrix.md for on-device checks.

`npm run test:ios-stream` runs a hardware-free stress harness through the real
Node adapter, JSONL bridge loop, Python bridge, and pinned upstream location API.
It replaces only the USB/tunnel/DVT peer, then checks repeated acknowledgements,
an in-place target update, concurrent discovery, and post-Restore silence.

`npm run test:native` launches Electron with isolated settings and exercises map
search, live OSRM road planning, coordinates, saved-place create/rename/delete, setup, preferences, and a
compact window. It performs read-only USB discovery but never invokes phone
preparation, Set, or Restore. Screenshots are written to `artifacts/`. It requires
a graphical desktop; live search and map tiles need internet access.

`npm run test:renderer-session` runs a separate, bounded Electron fixture with no
device adapters and all external requests blocked. Ten real-time heartbeats span
more than eight seconds, checking that Update stays enabled, the pending pin and
selected phone persist, focus is retained, recovery restores the controls, and
only an explicit Update submits the new target. It also checks route stop selection,
plan/start/pause/resume controls, and a moving map dot with fake device state. It uses existing Electron and
Playwright dependencies, temporary settings, and a 45-second deadline; no phone
runtime or network access is needed.

To check an already packaged app, set `GHOST_SMOKE_EXECUTABLE` to its executable and
run `node scripts/smoke-electron.mjs`. The check also requires both bundled runtimes
to report available. See docs/validation.md for the recorded local build results.

Automated transport tests use controlled doubles; they are not evidence of phone
compatibility. The project must be tested on actual target phone/OS combinations
before claiming all four connections are verified.

## License

GPL-3.0-or-later. See LICENSE and THIRD_PARTY_NOTICES.md.

For wireless setup, see [the Wi-Fi guide](SETUP.md#connect-over-the-same-wi-fi-network-017). Wi-Fi support is implemented and covered by automated tests; physical phone validation is still needed.
