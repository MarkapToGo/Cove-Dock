# Cove Dock

A Dock for the Mac that looks like Apple's, without Finder and on every screen. It belongs to Cove, the file browser in `../Cove-Folder`.

This is a first test version. It changes nothing in the system: Apple's Dock stays as it is.

- `scripts/build-app.sh` builds `build/Cove Dock.app`
- `swift test` runs the tests. With `DOCK_PICTURE=<folder>` they also take a picture of a grown Dock
- `Sources/DockCore`: order of the icons, their places, and reading the settings of Apple's Dock
- `Sources/CoveDock`: the app itself

## Next

1. Done: look, open dots, hiding, growing icons, every screen, files dropped on apps
2. Number badges, sorting by dragging, folders that open in the Dock, files into folders and Trash, minimized windows. Then hiding Apple's Dock, with a guard that brings it back
3. Window previews, Cove's shelf, live icons
