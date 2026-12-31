# TV Remote

A free iPhone remote for **Samsung** (Tizen, 2016+) and **LG** (webOS, 2014+) smart TVs.
No account, no subscription, no ads, no server in between: the app talks directly to your TV over Wi-Fi.
English and German.

## Features

- Direction pad with hold-to-repeat, or a **swipe pad** (swipe = arrows, tap = OK)
- **Settings** button that opens the TV's settings menu
- **iPhone volume buttons** control the TV volume (can be turned off)
- Volume, channel, media keys, number pad, color keys
- Keyboard: type text into search fields on the TV
- Quick-launch apps (Netflix, YouTube, …) and a list of all installed apps
- LG: input switching (HDMI 1, HDMI 2, …)
- **Paired TVs**: switch between several TVs without pairing again
- Finds TVs automatically (Bonjour plus a subnet scan), or enter the IP manually
- Warns when the TV is stuck on a different subnet (e.g. an old static IP)
- Wake-on-LAN (best effort)

## Install on your iPhone

Needs a Mac with Xcode 16 or later and an iPhone with iOS 17 or later. A free Apple ID is enough.

1. Copy `Config/Local.example.xcconfig` to `Config/Local.xcconfig` and enter your Team ID and a unique bundle identifier. `Local.xcconfig` is ignored by git.
2. Open `TVRemote.xcodeproj`, choose your iPhone as the run destination and press **Run** (⌘R).
3. If asked, turn on Developer Mode on the iPhone (Settings → Privacy & Security → Developer Mode).
4. The first time you open it, trust the developer under Settings → General → VPN & Device Management.
5. Allow local network access, pick your TV and choose **Allow** on the TV.

With a free Apple ID the app expires after 7 days. Just press **Run** in Xcode again; paired TVs and settings are kept.

> Don't set the team in Xcode's Signing & Capabilities tab: Xcode would write your Team ID into the project file. Use `Config/Local.xcconfig` instead.

## Pairing notes

- **Samsung** shows a prompt for "TV Remote". If it was denied: Settings → General → External Device Manager → Device Connection Manager → Device List.
- **LG** shows a prompt for "LG Remote App". The app uses the public pairing manifest that Home Assistant's `aiowebostv` also uses.
- LG "Settings" tries to open the full settings and falls back to the quick menu.

## How it works

- SwiftUI, iOS 17+, no third-party dependencies.
- One driver per brand (`SamsungDriver`, `LGDriver`) behind a shared `TVDriver` protocol.
- **Samsung:** WebSocket API on `wss://<ip>:8002` with a token (newer models) or `ws://<ip>:8001`.
- **LG:** SSAP on `wss://<ip>:3001` (older firmware: `ws://<ip>:3000`). Keys go through the pointer input socket.
- Self-signed TV certificates are accepted for private IP addresses only.
- Strings live in `TVRemote/Localizable.xcstrings` (English source, German translation).

## Development

- `Tools/mock-tv/`: mock Samsung and LG TVs (Python) to test the app in the Simulator without a real TV. See its README.
- `Tools/make_icon.swift`: draws the app icon.
- New UI text: write it in English in the code; Xcode adds it to `Localizable.xcstrings`, where you add the German translation.

## Not supported

Samsung TVs before 2016 and LG NetCast TVs (before 2014).

## Disclaimer

This is an independent project. It is not affiliated with, endorsed by or sponsored by Samsung or LG.
Samsung, Tizen, LG and webOS are trademarks of their respective owners.

## Credits

LG webOS protocol details and the public pairing manifest are taken from [aiowebostv](https://github.com/home-assistant-libs/aiowebostv) (Home Assistant).

## License

MIT, see [LICENSE](LICENSE).
