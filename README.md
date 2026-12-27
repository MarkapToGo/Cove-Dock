<div align="center">

<img src="docs/icon.png" width="128" alt="Cove Dock's icon: a white Dock with a smile, peeking up on blue">

# Cove Dock

**The Dock you know, with your windows in it.**<br>
It looks and moves like Apple's Dock. Point at an app and you see its windows.

[**Download for Mac**](https://github.com/MarkapToGo/Cove-Dock/releases/latest/download/Cove-Dock.dmg) &nbsp;·&nbsp; [All versions](https://github.com/MarkapToGo/Cove-Dock/releases) &nbsp;·&nbsp; [Report a problem](https://github.com/MarkapToGo/Cove-Dock/issues)

[What it can do](#what-it-can-do) &nbsp;·&nbsp; [Compared with Apple's Dock](#compared-with-apples-dock) &nbsp;·&nbsp; [Install](#install)

<img src="docs/pictures/top.png" width="900" alt="Cove Dock with three live window previews above the icon of Cove, with buttons to close, minimize and quit">

</div>

**Cove Dock exists mainly to get rid of Finder.** Apple's Dock always shows Finder and doesn't let you remove it. Cove Dock leaves it out. Finder itself stays on your Mac, untouched.

Cove Dock works on its own and needs no other app. If you also use the file browser [Cove](https://github.com/MarkapToGo/Cove), folders from the Dock open there. Without it, they open in Finder as usual.

Cove Dock takes the place of Apple's Dock while it runs, on every screen. It is a native app and doesn't collect anything about you.

## What it can do

<img src="docs/pictures/features.png" width="100%" alt="The features of Cove Dock. The list below has the same as text.">

<details>
<summary>The same as text</summary>

- **Act right on the picture:** Close, minimize, full screen. The purple button ends an app that hangs.
- **Look before you click:** Rest on a picture: the window shows in full size, where it really is.
- **Drag a window out:** Drop its picture on any screen, and the window moves there.
- **Folders open in place:** Files can stand there too. As a fan, a grid or a list, and closed as a folder or a stack.
- **One on every screen:** Each screen has its own Dock. No more fetching it from another one.
- **Left, right or all:** With a right click on a picture
- **Swipe:** Up fills, down minimizes
- **List of titles:** For apps with many windows
- **Other desktops:** Their windows are there too
- **Icons that grow:** As the pointer comes near
- **Hides at the edge:** Comes out when you touch it
- **Badges:** The red numbers of your apps
- **Minimized windows:** As a small picture in the Dock
- **Left, bottom or right:** Like Apple’s Dock
- **Connected drives:** A click opens them, a right click ejects them. Files can be dropped on them.
- **Click again:** A click on the app in front minimizes its windows, the next one brings them back. Off at first.
- **Only this screen:** Each Dock previews only the windows on its screen. Off at first.
- **Your settings:** Copied from Apple’s Dock
- **Keyboard:** ⌃F3, then arrows or letters, also in open folders. Return opens, Esc ends.
- **Downloads:** A bar on their folder shows how far they are
- **Assign To:** Apps open on the desktop you choose
- **A way back:** ⌥⌘D shows Apple’s Dock
- **Icon in the menu bar:** The face of Cove Dock, one of your own pictures, or none, from version 0.1.2.
- **Rounded icons:** Icons of another shape get that of the others. Switch it on in the settings, from version 0.1.1.
- **Your own icons (beta):** Choose another picture for any app. Switch it on in the settings, from version 0.1.1.
- **Ten languages:** The same as Cove

</details>

Cove Dock follows the language of your Mac: English, German, Spanish, French, Italian, Brazilian Portuguese, Russian, Japanese, Korean or Simplified Chinese.

## Compared with Apple's Dock

Its movements were filmed and its colors measured next to Apple's Dock, in light and dark mode, until hardly any difference was left.

| | Apple's Dock | Cove Dock |
|:--|:--|:--|
| Live window previews | – | ✓ |
| On every screen at once | – | ✓ |
| No Finder icon | – | ✓ |
| Connected drives, with Eject | – | ✓ |
| Processor while you move over it | 2.3 % | 1.9 % |
| Processor at rest | 0.02 % | 0.08 % |
| Memory at rest | 33 MB | 31 MB |
| "Assign To" a desktop | ✓ | ✓ |
| Progress of downloads on their folder | ✓ | ✓ |
| Keyboard control with ⌃F3 | ✓ | ✓ |
| Handoff from an iPhone | ✓ | – |

Memory counts the small helper that each of them has. Apple's Dock keeps running hidden behind Cove Dock, so the 31 MB come on top. With Clock in the Dock it is 4 MB more.

An open preview needs about 1 % of the processor, and nothing once it is closed. All numbers come from one Mac with Apple silicon and macOS 27.

<details>
<summary>Smaller differences</summary>

- Menu entries that apps make only for Apple's Dock are missing. Windows and "New Window" are there instead.
- macOS gives the Handoff icon only to Apple's own Dock.
- ⌃F3 opens Cove Dock while Apple's Dock is hidden. Otherwise it belongs to Apple's.
- The bar shows downloads of apps that tell macOS about them.
- "Assign To" works while Cove Dock runs. It moves an app a moment after it has started.
- Clock shows the time and Calendar the date. Other icons that apps draw live stay still, because apps give them only to Apple's Dock. An app that changes the picture on its own file is noticed.
- Java games show the icon of their modpack (set with the mod FancyMenu) or that of Minecraft. Cove Dock reads it from the files of the game, whichever launcher you use. Other Java programs show a cup of coffee, unless they were started with an icon.
- If the Dock is always visible, zoomed windows go behind it: macOS keeps space only for its own Dock.

</details>

## Install

1. Download [Cove-Dock.dmg](https://github.com/MarkapToGo/Cove-Dock/releases/latest/download/Cove-Dock.dmg) and open it.
2. Drag Cove Dock into Applications and open it there.
3. macOS says it can't check Cove Dock. Click **Done**.
4. Open **System Settings › Privacy & Security**, scroll down and click **Open Anyway**.

> [!NOTE]
> Steps 3 and 4 are needed once, because Cove Dock isn't registered with Apple's paid developer program. If you'd rather not trust a finished download, [build it yourself](#build-it-yourself).

**Updates come by themselves.** Cove Dock looks once a day, loads a new version in the background and uses it after the next restart. Every update has to carry the project's own signature, otherwise it is refused. You can switch updates off in the settings.

You need macOS 26 or later. So far it is only tested on macOS 27 with Apple silicon. You get to the settings from the menu bar, with a right click on the dividing line in the Dock, or by opening the app a second time.

**Two permissions are optional.** The Dock itself works without them, window previews need the first:

| Permission | What it is for |
|:--|:--|
| Screen Recording | The pictures of your windows. They stay on your Mac and are never saved. |
| Accessibility | Closing, minimizing and moving windows, and minimized windows in the Dock. macOS 27 lists it as "System & App Protection Override". |

> [!TIP]
> At the very first start Cove Dock asks whether to hide Apple's Dock. It is only hidden: it comes back with your settings when you quit Cove Dock, and also if it crashes. If it ever stays away, press ⌥⌘D.

## Build it yourself

Building it only needs Apple's command line tools with Swift 6.2 or later. If they are missing, `xcode-select --install` gets them.

```bash
git clone https://github.com/MarkapToGo/Cove-Dock.git
cd Cove-Dock
./scripts/build-app.sh
open "build/Cove Dock.app"
```

A copy you built yourself doesn't update itself.

<details>
<summary>More for developers</summary>

| Command | What it does |
|:--|:--|
| `./scripts/test.sh` | Runs the tests |
| `./scripts/make-dmg.sh` | Packs the built app into an installer |
| `./scripts/build-signed.sh` | Builds the app with the project's certificate, so that permissions stay after an update |
| `./scripts/make-release.sh 0.1.0` | Builds the signed installer and the download for updates. A tag such as `v0.1.0` makes GitHub do this and publish it. |
| `./scripts/install.sh` | Puts the built app into Applications |
| `./scripts/make-icon.sh` | Compiles the icon after a change in Icon Composer (needs Xcode) |
| `./scripts/pictures.sh` | Draws the pictures on this page |

`Sources/DockCore` holds what can be tested without a screen: order and places of the icons, Apple's settings, moving files without replacing any. `Sources/CoveDock` is the app. In it, `AppleDockKeeper` hides Apple's Dock, and a second process brings it back if the first one ends.

`DOCK_COMPARE=<folder> swift test` takes pictures to hold against Apple's Dock and measures the work.

</details>

---

<sub>Cove Dock isn't connected to Apple. The icons in the picture belong to their owners.</sub>
