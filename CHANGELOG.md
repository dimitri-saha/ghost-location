# Changelog

## 0.2.4

- Add an Intel Mac installer (`Ghost-0.2.4-mac-x64.dmg`) with the iPhone app built in. Intel Macs previously had only 0.1.7 from the original project.
- Pin cryptography 48.0.1 for Intel Mac builds: newer versions ship no Intel macOS wheels, and a source build linked the wrong OpenSSL.
- Update the app smoke test for road-speed routes (it still expected a fixed 45 mph).

## 0.2.3

- Recommend Sideloadly for installing the iPhone app, with step-by-step instructions in the Mac app's **iPhone app** guide and the README. AltStore still works; SideStore is listed as optional because its Apple Account sign-in has been failing (ADI and 401 errors).

## 0.2.2

- Fix "Socket(Os { code: 32, kind: BrokenPipe })" in the Ghost iPhone app. iOS 26.4 and later close developer connections that use the older lockdown pairing file, so **Create pairing file** now makes a Remote Pairing file (over USB, no prompt on the iPhone) and the iPhone app connects through Remote Pairing. Older pairing files still work on older iOS. If you saw this error, create a new pairing file and import it.
- The iPhone app reconnects by itself when the connection drops (for example when Wi-Fi goes off): it holds the location or route and carries on once the iPhone is back on Wi-Fi, instead of stopping with an error.
- Document that the iPhone app needs a Wi-Fi network to set a location (iOS refuses the connection on cellular alone), and that LocalDevVPN should be restarted after switching networks.

## 0.2.1

- Fix **Create pairing file**, which failed with "The "data" argument must be of type string… Received undefined": the pairing file was created but dropped before the save dialog.

## 0.2.0

- Support iPhones on iOS 27, including the newest models: install Apple's Cryptex1 developer disk image over the secure tunnel. Fixes "KeyError: 'ApBoardID'" when creating a pairing file or connecting.
- Fix "Ghost is damaged and can't be opened" after downloading: the Mac app is now properly signed (ad-hoc).
- Update pymobiledevice3 to 11.70.0.
- Numbered 0.2.0 so it doesn't share version numbers with the original project's 0.1.10–0.1.12.

## 0.1.9

- The Mac app now includes the Ghost iPhone app. Click **iPhone app** in the toolbar for a four-step guide: save `Ghost.ipa`, install it with SideStore, AltStore or Sideloadly, create the pairing file, and turn on LocalDevVPN.
- Add `ios/scripts/build-ipa.sh`, which builds the unsigned `Ghost.ipa`; Mac builds bundle it.
- Rewrite the README and setup guide around the new flow.

## 0.1.8

- Realistic route driving: each street's typical speed from OSRM instead of a flat 45 mph, slowing for turns, roundabouts and U-turns, smooth acceleration and braking.
- Stop at stop signs (2–4 s) and traffic lights (green about half the time, otherwise 5–40 s) found in OpenStreetMap through Overpass; best effort, routes still play if the lookup fails.
- Add the iPhone companion app (`ios/`): set the location from the phone itself through LocalDevVPN and idevice, with place search, routes, saved places and background running.
- Add **Create iPhone pairing file** to the desktop app for the companion app's one-time setup.
- The companion app and live stop-sign data have not been validated on a physical iPhone yet.

## 0.1.7

- Offer Switch to Wi-Fi after a working USB session when the computer has an active Wi-Fi interface.
- Replace the active-session connection lock with a same-phone handoff that carries the current point and resumes a running route.
- Keep USB active during wireless discovery; try USB recovery if the new Wi-Fi session fails.
- Add USB-assisted Android Wi-Fi setup and keep manual Android 11+ pairing available.
- Add handoff, recovery, host-network and renderer regression coverage. Physical Wi-Fi handoff still needs device validation.

## 0.1.6

- Add explicit USB and same-network Wi-Fi connection modes on Mac and Windows.
- Enable trusted iPhone Wi-Fi connections after a one-time USB setup; iOS 17.4+ required.
- Pair Android 11+ using Wireless debugging, with separate pairing and connection ports.
- Preserve Android phone identity across changed Wi-Fi ports and reject reused addresses belonging to another phone.
- Keep fixed-location refreshes and one-second route updates over Wi-Fi; pause routes on connection loss.
- Add guided setup, pairing-code cleanup, transport and UI tests. Physical Wi-Fi validation remains pending.

## 0.1.5

- Plan driving routes through 2–12 ordered map/search stops using OSRM and OpenStreetMap roads.
- Move along the full road geometry at 45 mph, sending a coordinate update every second from the Electron main process.
- Add a route line, moving location dot, distance, remaining time, Pause, Resume, and destination hold.
- Pause motion on disconnect, sleep, or delayed USB writes. Same-phone reconnect holds the last attempted point until explicit Resume; Restore cancels playback.
- Reuse the live iPhone connection and Android helper for moving targets without repeating setup every second.
- Add route geometry, timer, lifecycle, adapter, renderer, and real routing-service checks. These do not establish physical phone behavior.

## 0.1.4

- Add a first-run survey for Mac/Windows and iPhone/Android, with a focused USB
  setup checklist for each of the four combinations.
- Save the selected setup locally and make it available again from Setup and Settings.
- Replace the dense green studio interface with a larger, neutral map-first layout,
  restrained glass controls, standard icons, system typography, and clearer status text.
- Exercise all four setup guides in the isolated native smoke test without sending
  phone location commands.

## 0.1.3

- Accept Android 14's nonzero `am stopservice` result only after `dumpsys`
  confirms that both location services stopped.
- Allow Google's official 32-bit Windows `adb.exe` on Windows x64 while keeping
  the bundled Windows iPhone sidecar check strictly x64.
- Verify the real Android adapter and Appium Settings helper on an Android 14
  emulator with two location targets, helper readback, and cleanup. This is
  component coverage; physical USB acceptance still requires an Android phone.

## 0.1.2

- Automatically discard an unresolved `unknown`, `waiting`, or `error` recovery
  record when a different usable USB phone is discovered, allowing the new phone
  to be prepared and have a location set without manual journal cleanup.
- Cancel pending retries and reset the old adapter transport when that record is
  discarded. Ghost does not send Restore to the absent old phone, which may retain
  its simulated location until it is restarted or restored separately.
- Keep `active`, `applying`, `reconnecting`, and `stopping` sessions protected from
  automatic replacement.

## 0.1.1

- Reassert the fixed iPhone location on a one-second loop with awaited DVT command acknowledgements; show acknowledgement time and count without claiming a phone-app GPS measurement.
- Preserve a healthy iPhone connection during discovery polling while fresh acknowledgements continue. Android's helper emits timestamped fixes every two seconds; desktop status identifies helper readback separately.
- Recover the same device and applied target after USB replug within the same running Ghost process. Allow same-phone retry and target updates after a connection failure; application restart still requires manual Retry or Restore.
- Make Restore cancel automatic reconnection, including while offline or recovery is pending, and preserve focused controls during state updates.

These are implementation changes validated with software checks and controlled
transports. They do not establish physical Set/Update/Restore behavior or
phone-app compatibility; see `docs/hardware-test-matrix.md`.
