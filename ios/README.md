# Ghost for iPhone (companion app, scaffold)

Sets the phone's location from the phone itself, with no computer attached. It uses
the same developer-services chain as the desktop sidecar (CoreDeviceProxy → RSD →
DVT `LocationSimulation`) through [idevice](https://github.com/jkcoxson/idevice).
It talks to the phone's own services through a loopback VPN.

Status: builds for device and simulator. **Not yet tested on a real iPhone.**

## Features

- **Place:** tap the map, search, or pick a saved place, then Set location / Restore.
- **Route:** up to 12 stops on an OSRM road route (same as the desktop), one update a
  second. It drives at each street's typical speed, slows for turns, and stops at stop
  signs and lights from OpenStreetMap (2–4 s at a sign, 0–40 s at a light). Speeding
  up and braking are gradual. Pause, Resume, Restore. The stop-sign lookup uses public
  Overpass servers that are often busy; without it the drive still follows road speeds
  and turns. Route points are sent to the OSRM and Overpass servers.
- **Search:** Apple Maps place search, biased to the area on screen.
- **Saved places:** the star button saves the pin. The list is stored on the phone only.
- **Background:** while a location is set, the app keeps background location updates
  running, so it keeps sending after you switch apps or lock the phone. The blue
  status-bar indicator shows it is on. Restore turns it off. Allow location access
  when asked.

## What the computer is still needed for

| When | Why |
| --- | --- |
| First setup | Install the app with your Apple Account, and create the pairing file. |
| Every 7 days (free Apple Account) | Apple expires free-account installs. A paid developer account lasts a year. |
| After every iPhone restart | A restart unmounts the developer disk image. Create a new pairing file in Ghost (this mounts it again). |

## Setup

Most people should use the **iPhone app** button in the Ghost Mac app, which saves the
prebuilt `Ghost.ipa` and walks through installing it with Sideloadly (or AltStore or SideStore).
`scripts/build-ipa.sh` builds that unsigned `Ghost.ipa` into `resources/iphone/`.

To run it from Xcode instead:

1. `ios/scripts/fetch-idevice.sh` downloads the pinned, checksum-verified xcframework.
2. Open `ios/GhostCompanion.xcodeproj`. Under Signing, choose your team and change
   the bundle identifier from `com.example.ghost-companion`. Run it on the iPhone.
3. In Ghost on the computer, connect the iPhone by USB. Open Connection → Manual
   setup and choose **Create iPhone pairing file**. AirDrop the file to the phone
   and import it in the app.
4. Install **LocalDevVPN** from the App Store on the iPhone and turn it on. Its
   address, 10.7.0.1, is the app's default and can be changed in Settings.
5. Tap the map, then **Set location**.

The pairing file grants developer access to the phone. Don't share it.

## Not built yet

- Mounting the developer image on the phone, which would remove the restart refresh.
  idevice has `image_mounter_mount_personalized`, but it needs the image files and a
  personalization manifest from Apple's TSS server.
- A built-in VPN. The Network Extension entitlement needs a paid developer account,
  so the app relies on LocalDevVPN for now.

## Checks

`ios/Tests/run.sh` runs the route-math self-check on the Mac.
