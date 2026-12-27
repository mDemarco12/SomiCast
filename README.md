# SomiCast

A native menu bar app for macOS 14 or later. Share a window, display, or rectangular region in a local preview or on an extended display.

## Quick start

1. Double-click **SomiCast.app** in Finder, then click the AirPlay-style icon in your Mac’s menu bar.
2. Click **Load sources** and grant screen recording access when prompted. Reopen SomiCast if macOS asks.
3. Choose **Local preview** or a connected display under **Destination**. Pick a source and click **Start sharing**. To include sound, turn on **Share audio** before starting. To share a region, choose a display under **Regions** and drag over its thumbnail.
4. Reopen the menu to **Pause**, **Resume**, **Switch source**, or **Stop**. Stop sharing before changing destinations.

## Connect a TV

1. Click **Connect TV…** in SomiCast. In **Displays** settings, use **Add Display (+)** to select your AirPlay TV. Set **Use as** to **Extended display** and keep your Mac as the main display.
2. Reopen the SomiCast menu and choose the TV under **Destination**. Select what to share and click **Start sharing**.

## FAQs

**Why isn’t my TV listed?**  
Check that the TV appears in **System Settings → Displays** as an extended secondary display, then reopen SomiCast or click its refresh button. If the TV is missing from Displays, try **Control Center → Screen Mirroring**, choose the TV, and select **Extend**.

**Why can’t I see my windows?**  
In **System Settings → Privacy & Security**, allow SomiCast under **Screen Recording** or **Screen & System Audio Recording**, depending on your macOS version. Reopen SomiCast and click **Load sources**. Restore minimized windows before selecting them.

**Can I share one browser tab?**  
Move the tab into its own browser window and select that window. SomiCast shares everything visible in the selected window. Display and region sharing can also include other windows and notifications.

**Does SomiCast share sound?**  
Yes. Turn on **Share audio** and choose the TV under **Audio output** for external sharing. If the TV is missing, check **Sound Settings…** to see whether macOS offers it as a sound output, then reopen SomiCast. You can turn off shared audio while presenting. Pause the session to enable audio or change its output, then resume.

**What audio will others hear?**  
Window sharing includes audio from its entire app, including other windows and tabs. Display and region sharing can include other apps and system sounds. The original audio continues playing through its macOS output. If that output is also the TV, you may hear both copies. Use separate outputs where macOS and the receiver support it.

**Why is my TV black after I click Stop?**  
SomiCast leaves a black cover to hide the extended desktop. Disconnect the TV through **Control Center → Screen Mirroring** before removing the cover or quitting. The desktop can be visible before sharing starts, during system transitions, or if the app quits unexpectedly.

**Where are the quality settings and shortcuts?**  
Click the gear in SomiCast. You can set video quality, pointer visibility, floating controls, launch at login, and keyboard shortcuts. When shortcuts are enabled, use your chosen modifiers with **P** to pause or resume, **S** to stop, or **K** to open or close the menu.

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
