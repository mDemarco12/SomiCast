# SomiCast

A native macOS 14+ menu bar utility for presenting a window, display or rectangular region in a local preview or on an extended display. Video only. The app uses system frameworks and has no third-party dependencies.

**Start with harmless content.** An extended TV is a desktop. It can show other content before the cover appears, during system transitions and after quitting. macOS may also send system audio to the TV independently of SomiCast. Check Sound settings. For sensitive presentations consider Control Center's own window sharing where supported.

## Run the local build

Double-click **SomiCast.app** in the SomiCast folder in Finder.
1. Click the AirPlay-style menu bar icon. There is no Dock window. Choose **Load sources** and grant macOS Screen & System Audio Recording access if prompted. The permission name varies by OS. Quit and reopen if required. The app uses this access to generate thumbnails and capture video.
2. Leave **Local preview** selected. Select a window and click **Start sharing**. The menu bar icon changes during capture. The preview can be resized. Stop before changing destinations.
3. Click **Connect TV…** next to **Destination** in SomiCast. In **System Settings → Displays**, use **Add Display (+)** to choose your AirPlay TV. Select the TV and set **Use as** to **Extended display**, keeping the Mac as the main display. Reopen SomiCast and choose the TV in **Destination**. If pairing from Displays is unavailable, use **Control Center → Screen Mirroring** and choose **Extend**.
4. Choose a window, display or region. For a region, choose its source display and drag on the thumbnail. Display and region capture include other windows and notifications inside the area. For one browser tab, move it into a separate browser window.
5. Open the menu while sharing to pause, resume, switch sources, or stop. Refresh renews thumbnails. Gear settings offer quality, cursor, launch at login, floating controls and shortcut presets. With shortcuts enabled, use the selected modifiers with P to pause or resume, S to stop and K to toggle the panel.
6. Stop leaves a black cover on the external display. **Disconnect AirPlay through Control Center before dismissing the cover.** Dismissing it while still connected reveals the desktop. The app cannot prevent exposure on crash or forced termination.

## Develop in VS Code or Terminal

Install Apple's Command Line Tools with a macOS 14.2+ SDK and Swift 5.10+ (tested with SDK 15.2 and Swift 6.0.3). No Xcode project, package downloads or Rust installation required. Run from the project root. Quit an existing instance before rebuilding. An ad-hoc signature may require renewing permission after changes.

```sh
./scripts/build
./scripts/run
./scripts/test
./scripts/build release
SomiCast.app/Contents/MacOS/SomiCast --smoke-test
./scripts/dmg
```

The VS Code task list includes build, run, test and release packaging. The build wrapper uses local SwiftPM caches and disables SwiftPM's manifest sandbox for this dependency-free local manifest. Use only trusted package sources. The standalone test command needs no XCTest. With full Xcode selected, the same tests are also available through `swift test`. The smoke check briefly creates a preview containing synthetic data and exits. It does not request capture access.

## Distribution

The local bundle uses an ad-hoc signature, and the DMG is for local testing. Install a stable signed build in Applications before testing login items. For distribution, replace the local bundle ID with one you control, select a current full Xcode via Developer Settings, install your Developer ID Application certificate and configure a notarytool keychain profile. After hardware validation, use your identity and profile in these commands.

```sh
SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" ./scripts/dmg
codesign --timestamp --sign "Developer ID Application: Your Name (TEAMID)" dist/SomiCast.dmg
xcrun notarytool submit dist/SomiCast.dmg --keychain-profile SomiCast --wait
xcrun stapler staple dist/SomiCast.dmg
xcrun stapler validate dist/SomiCast.dmg
```

See [architecture and tradeoffs](docs/architecture.md) and the [hardware test checklist](docs/validation.md).
