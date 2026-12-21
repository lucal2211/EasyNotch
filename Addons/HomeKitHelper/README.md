# EasyNotch Home (HomeKit add-on)

A tiny Mac Catalyst app without a window. It reads your Home with Apple's HomeKit framework and passes
it to EasyNotch, which then shows every accessory live in the Smart Home tab: on/off, brightness and
blind sliders, temperatures, locks, garage doors, scenes, and motion / contact / leak alerts in the
closed notch.

## Why it isn't a download

HomeKit on the Mac is only available to Mac Catalyst apps signed with the `com.apple.developer.homekit`
entitlement, and Apple only puts that entitlement into:

- development profiles of a **paid** Apple Developer Program team, for Macs registered to that team, and
- Mac App Store builds.

Free (personal) teams can't get it, and Developer ID builds (the kind you can share as a download) can't
either. So everyone who wants the add-on has to build it for their own Mac.

## Building

Requirements: Xcode, a paid Apple Developer account signed in under *Xcode → Settings → Accounts*.

1. Put your team ID into `project-options.json` (`DEVELOPMENT_TEAM`) and run `Scripts/generate-projects.sh`.
2. Build and install:
   ```sh
   cd Addons/HomeKitHelper
   xcodebuild -project EasyNotchHome.xcodeproj -scheme EasyNotchHome -configuration Release \
     -destination 'platform=macOS,variant=Mac Catalyst,arch=arm64' -derivedDataPath /tmp/HomeBuild \
     -allowProvisioningUpdates -allowProvisioningDeviceRegistration build
   mkdir -p ~/Library/Application\ Support/EasyNotch/Add-ons
   cp -R /tmp/HomeBuild/Build/Products/Release-maccatalyst/EasyNotchHome.app ~/Library/Application\ Support/EasyNotch/Add-ons/
   ```
3. In EasyNotch: *Settings → Smart Home → HomeKit add-on → Check again*. EasyNotch starts the add-on;
   allow access to your Home when macOS asks.

## How it talks to EasyNotch

The add-on listens on `127.0.0.1` (random port) and writes the port and a random token to
`~/Library/Application Support/EasyNotch/home-helper.json` (readable by your user only). EasyNotch
connects, sends the token with every request and receives newline-delimited JSON: a snapshot of all
homes whenever something changes, and events when a sensor triggers. The message types are in
`HomeKitProtocol.swift`, shared with EasyNotch (`Scripts/sync-homekit-protocol.sh`).
