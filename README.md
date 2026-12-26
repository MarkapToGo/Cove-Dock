# Cove Dock

A Dock for the Mac that looks like Apple's, without Finder and on every screen. It belongs to Cove, the file browser in `../Cove-Folder`.

It copies Apple's Dock: look, settings, three positions, growing icons, hiding, sorting by dragging, badges, jumping icons, menus, folders as fan, grid or list, minimized windows and the Trash.

- `scripts/build-app.sh` builds `build/Cove Dock.app`. Opening the app a second time shows its settings
- `scripts/make-icon.sh` compiles the icon after a change in Icon Composer (needs Xcode). All drawn icons are in `Design/Icons`
- `swift test` runs the tests. `DOCK_COMPARE=<folder>` takes pictures to hold against Apple's Dock and measures the work. With `DOCK_PICTURE=<folder>` they also take pictures
- `Sources/DockCore`: order and places of the icons, Apple's settings, moving files without replacing any
- `Sources/CoveDock`: the app. `AppleDockKeeper` hides Apple's Dock, and a second process brings it back if this one ends. If it ever stays away: ⌥⌘D

## Only here

- Live pictures of an app's windows when pointing at it. Click one to bring it to the front, or close, minimize and enlarge it right there. Resting on a picture shows the window in full size
- One Dock on every screen

## Not like Apple's

- No "Assign To" a desktop, no Handoff icon of an iPhone, no progress of downloads and no keyboard control with ⌃F3
- Menu entries that apps make only for Apple's Dock. Windows and "New Window" are there instead
- Icons that apps draw live, except the date of Calendar
- Without hiding, zoomed windows go behind the Dock: macOS keeps space only for its own
