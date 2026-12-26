<div align="center">

<img src="docs/icon.png" width="128" alt="Cove Dock's icon: a white Dock with a smile, peeking up on blue">

# Cove Dock

**The Dock you know, with your windows in it.**<br>
It looks and moves like Apple's Dock. Point at an app and you see its windows.

[What it can do](#what-it-can-do) &nbsp;·&nbsp; [Compared with Apple's Dock](#compared-with-apples-dock) &nbsp;·&nbsp; [Install](#install)

<img src="docs/pictures/top.png" width="900" alt="Cove Dock with three live window previews above the icon of Cove, with buttons to close, minimize and quit">

</div>

Cove Dock takes the place of Apple's Dock while it runs, on every screen and without Finder. It is a native app, belongs to the file browser [Cove](https://github.com/MarkapToGo/Cove), and doesn't collect anything about you.

## What it can do

<img src="docs/pictures/features.png" width="100%" alt="The features of Cove Dock. The list below has the same as text.">

<details>
<summary>The same as text</summary>

**On every window preview**

- **Window buttons:** Close, minimize, full screen
- **Close all windows:** With one click
- **Quit or force quit:** When an app hangs
- **Full size:** Rest on a picture to see it
- **Drag it out:** And the window moves there
- **Left, right or all:** In the menu of a right click
- **Swipe:** Up fills, down minimizes
- **List of titles:** For apps with many windows
- **Other desktops:** Their windows are there too

**The Dock**

- **Folders open in place:** As a fan, a grid or a list, and closed as a folder or a stack.
- **One on every screen:** Each screen has its own Dock. No more fetching it from another one.
- **Icons that grow:** As the pointer comes near
- **Hides at the edge:** Comes out when you touch it
- **Left, bottom or right:** Like Apple’s Dock
- **Badges:** The red numbers of your apps
- **Jumping icons:** While an app is starting
- **Minimized windows:** As a small picture in the Dock
- **Trash:** Drop files on it, empty it
- **Sort by dragging:** Pull an icon out to remove it
- **Recent apps:** If you want to see them
- **Your settings:** Copied from Apple’s Dock
- **A way back:** ⌥⌘D shows Apple’s Dock
- **Two languages:** English and German

</details>

## Compared with Apple's Dock

Its movements were filmed and its colors measured next to Apple's Dock, in light and dark mode, until hardly any difference was left.

| | Apple's Dock | Cove Dock |
|:--|:--|:--|
| Live window previews | – | ✓ |
| On every screen at once | – | ✓ |
| No Finder icon | – | ✓ |
| Processor while you move over it | 2.3 % | 1.9 % |
| Processor at rest | 0.02 % | 0.08 % |
| "Assign To" a desktop | ✓ | – |
| Progress of downloads | ✓ | – |
| Keyboard control with ⌃F3 | ✓ | – |
| Handoff from an iPhone | ✓ | – |

An open preview needs about 1 % of the processor, and nothing once it is closed. All numbers come from one Mac with Apple silicon and macOS 27.

<details>
<summary>Smaller differences</summary>

- Menu entries that apps make only for Apple's Dock are missing. Windows and "New Window" are there instead.
- Icons that apps draw live stay still, except the date of Calendar.
- If the Dock is always visible, zoomed windows go behind it: macOS keeps space only for its own Dock.

</details>

## Install

There is no finished download yet. Building it only needs Apple's command line tools with Swift 6.2 or later. If they are missing, `xcode-select --install` gets them.

```bash
git clone https://github.com/MarkapToGo/Cove-Dock.git
cd Cove-Dock
./scripts/build-app.sh
open "build/Cove Dock.app"
```

You need macOS 26 or later. So far it is only tested on macOS 27 with Apple silicon. Open the app a second time to see its settings.

**Two permissions are optional.** The Dock itself works without them, window previews need the first:

| Permission | What it is for |
|:--|:--|
| Screen Recording | The pictures of your windows. They stay on your Mac and are never saved. |
| Accessibility | Closing, minimizing and moving windows, and minimized windows in the Dock. macOS 27 lists it as "Override System & App Protections". |

> [!TIP]
> Apple's Dock is only hidden. It comes back with your settings when you quit Cove Dock, and also if it crashes. If it ever stays away, press ⌥⌘D.

<details>
<summary>More for developers</summary>

| Command | What it does |
|:--|:--|
| `swift test` | Runs the tests |
| `./scripts/install.sh` | Puts the built app into Applications |
| `./scripts/make-icon.sh` | Compiles the icon after a change in Icon Composer (needs Xcode) |
| `./scripts/pictures.sh` | Draws the pictures on this page |

`Sources/DockCore` holds what can be tested without a screen: order and places of the icons, Apple's settings, moving files without replacing any. `Sources/CoveDock` is the app. In it, `AppleDockKeeper` hides Apple's Dock, and a second process brings it back if the first one ends.

`DOCK_COMPARE=<folder> swift test` takes pictures to hold against Apple's Dock and measures the work.

</details>

---

<sub>Cove Dock isn't connected to Apple. The icons in the picture belong to their owners.</sub>
