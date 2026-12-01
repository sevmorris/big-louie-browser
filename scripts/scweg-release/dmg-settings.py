# FORK(seven): dmgbuild settings for Big Louie Browser's installer window.
#
# Used by scripts/scweg-release.sh. dmgbuild writes the window's .DS_Store directly, so a
# release needs no Finder, no GUI session and no automation permission.
#
#   dmgbuild -s scripts/scweg-release/dmg-settings.py \
#            -D app=<App.app> -D license=<LICENSE.md> -D about=<ABOUT-BIG-LOUIE.txt> \
#            "Big Louie Browser" out.dmg
#
# The app and the Applications link sit on the top row, for the usual drag; the licence and
# the note about what this build is sit underneath, where they're seen but not in the way.
import os.path

app = defines.get("app")
license_file = defines.get("license")
about_file = defines.get("about")

format = "UDZO"
compression_level = 9
files = [app, license_file, about_file]
symlinks = {"Applications": "/Applications"}
icon_locations = {
    os.path.basename(app): (150, 140),
    "Applications": (410, 140),
    os.path.basename(license_file): (150, 320),
    os.path.basename(about_file): (410, 320),
}

window_rect = ((240, 160), (560, 440))
default_view = "icon-view"
icon_size = 112
text_size = 13
arrange_by = None
grid_offset = (0, 0)
label_pos = "bottom"

show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
