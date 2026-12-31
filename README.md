<img src="design/icon/AppIcon.png" width="128" alt="Essentials' icon: a cube seen from above">

# Essentials

Three small everyday tools behind one menu-bar icon. For macOS 27.

| Tool | What it does |
|---|---|
| **quickUschovna** | Drop files, get an [Úschovna](https://www.uschovna.cz) link on your clipboard. |
| **Compressor** | Drop a video or photos, get a smaller copy that fits Discord, Instagram or an email. Or the same one as JPG, PNG, HEIC or MP4. |
| **BetterTab** | ⌘§, the key above Tab, switches between the front app's windows. ⌘⇥ shows which apps have several. |

## Install

1. Download the `.dmg` from [the latest release](https://github.com/Luksanss/Essentials/releases/latest)
   and drag Essentials to Applications.
2. The first launch is blocked because the app isn't notarized: System Settings → Privacy &
   Security → Open Anyway.
3. For BetterTab, switch Essentials on under Accessibility when macOS asks.
4. Optional, for Finder's right-click menu: right-click a file → Quick Actions › Customize… → tick
   Send with Úschovna and Compress with Essentials.

To update, click the icon → Check for Updates….

## Use

- **Drop:** drag files towards the menu-bar icon and drop them where the zone says: send, a
  preset, Custom… for your own settings, which you can keep as a preset, or another format.
- **Drag out:** pull the finished file straight from the bubble, or from the icon's Recent list.
- **Finder:** right-click → Quick Actions.
- **⌘§:** hold ⌘ and press the key above Tab.
- **The icon:** click it for what's running, your links and files from the last 14 days, and a
  switch for each tool. Space previews a file, and a link can show its QR code.

## Good to know

- **Sending is unofficial and can break any day.** Úschovna has no API, so the app uploads the way
  their website does. Recipients see your email address.
- **Your original is never changed.** The copy lands next to it and on your clipboard.
- **It goes online only to send, and when you choose Check for Updates….** No analytics.

## Build

Open `Essentials.xcodeproj`, choose your team for all three targets, and build the Essentials
scheme. Don't use "Sign to Run Locally": macOS would forget the Accessibility grant on every
rebuild. How it works and where the work stands: [`docs/`](docs/).
