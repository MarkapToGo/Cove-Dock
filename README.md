# Cove Dock

A Dock for the Mac that looks like Apple's, without Finder and on every screen. It belongs to Cove, the file browser in `../Cove-Folder`.

It copies Apple's Dock: look, settings, three positions, growing icons, hiding, sorting by dragging, badges, jumping icons, menus, folders as fan, grid or list, minimized windows and the Trash.

- `scripts/build-app.sh` builds `build/Cove Dock.app`. Opening the app a second time shows its settings
- `swift test` runs the tests. With `DOCK_PICTURE=<folder>` they also take pictures
- `Sources/DockCore`: order and places of the icons, Apple's settings, moving files without replacing any
- `Sources/CoveDock`: the app. `AppleDockKeeper` hides Apple's Dock, and a second process brings it back if this one ends. If it ever stays away: ⌥⌘D

## Not like Apple's

- Menu entries that apps make only for Apple's Dock. Windows and "New Window" are there instead
- Icons that apps draw live, such as the date of Calendar
- "Open at Login" in the menu of other apps
- Without hiding, zoomed windows go behind the Dock: macOS keeps space only for its own
