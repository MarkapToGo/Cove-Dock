# How the installer window looks. Read by dmgbuild, see make-dmg.sh.
import os
files = [os.path.join(defines["root"], "build/Cove Dock.app")]
symlinks = {"Applications": "/Applications"}
background = defines["background"]
format = "ULFO"
window_rect = ((200, 200), (600, 380))
default_view = "icon-view"
show_status_bar = show_tab_view = show_toolbar = show_pathbar = show_sidebar = False
icon_size = 112
text_size = 13
icon_locations = {"Cove Dock.app": (160, 190), "Applications": (440, 190)}
