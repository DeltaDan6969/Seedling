# Seedling

Seedling is a BitTorrent client for iPhone and iPad, built in the style of uTorrent and iTorrent. Its engine is **libtorrent**, the same engine qBittorrent, Deluge and iTorrent use. Finished files are saved to **Files › On My iPhone › Seedling**.

## Features
- Add downloads from magnet links (paste them, or tap one in Safari), from `.torrent` files (open them from Files, the share sheet or AirDrop), or from a `.torrent` URL
- Choose which files to download before a download starts, and change your choice per file afterwards
- See live download and upload speeds, ETA, seeds and peers, ratio, and total speed
- Pause, resume or remove a download. Swipe actions and long-press menus work too. Removing a download asks whether to keep its files or delete them
- Turn on sequential download if you want to watch a video while it's still downloading (for example in VLC)
- See each download's trackers, add your own, force a re-check or force a re-announce
- Keep downloading in the background (with a silent-audio keep-alive) and get a notification when a download finishes
- Open, share or show a finished file in the Files app straight from the app
- Settings: speed limits, queue limits, how many peers and seeds to connect to at once (50 to 1,000, default 200), DHT, local peer discovery, µTP, UPnP, NAT-PMP, listening port and encryption

## Project layout
```
project.yml            XcodeGen spec (the .xcodeproj is generated, not committed)
Seedling.xcworkspace   Workspace = Seedling + LibTorrent wrapper project
scripts/bootstrap.sh   Fetches + builds libtorrent, CA certs, runs XcodeGen
codemagic.yaml         Two workflows: testflight and adhoc
Seedling/              SwiftUI app source
```

## Building with Codemagic
1. Push this folder to a GitHub, GitLab or Bitbucket repo, and add that repo in Codemagic.
2. In Codemagic, go to **Team settings › Integrations › Developer Portal**. Add an App Store Connect API key and name it **`Seedling ASC`**. You can create the key in App Store Connect under Users and Access › Integrations, with the App Manager role.
3. Open `codemagic.yaml` and change every `com.yourname.seedling` to your own bundle ID.
4. Pick a workflow:
   - **testflight**: first create the app in App Store Connect (My Apps › + › New App) with that bundle ID. Then run the workflow and add yourself as an **internal** tester. Internal TestFlight builds don't go through App Review, and each build lasts 90 days.
   - **adhoc**: first register your iPhone's UDID at developer.apple.com › Devices. Then run the workflow and install the `.ipa` from the build page, or with Sideloadly or Apple Configurator.
5. The first build takes the longest, roughly 20–40 minutes, because it compiles libtorrent and Boost.

## Building locally (Mac)
```bash
brew install xcodegen cmake boost
BUNDLE_ID=com.yourname.seedling DEVELOPMENT_TEAM=YOURTEAMID ./scripts/bootstrap.sh
open Seedling.xcworkspace
```

## Notes
- The App Store doesn't accept torrent clients, so install Seedling through TestFlight (internal testers), Ad Hoc or another sideloading method.
- The engine comes from [XITRIX/LibTorrent-Swift](https://github.com/XITRIX/LibTorrent-Swift), pinned to a fixed commit in `bootstrap.sh`. libtorrent itself is BSD-licensed.
- Only download content you have the right to download and share.
