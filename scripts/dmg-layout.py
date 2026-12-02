#!/usr/bin/env python3
"""Write the Finder layout into a mounted writable disk image.

Finder's own scripting interface is not reliable in headless builds, so this writes the same
`.DS_Store` records Finder uses: window bounds, icon view options, the background alias, and
the package and document icon positions. The vendored ds_store and mac_alias packages are MIT
licensed.
"""

import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, 'vendor'))

import mac_alias  # noqa: E402
from ds_store import DSStore  # noqa: E402


def main():
    if len(sys.argv) != 4:
        raise SystemExit('usage: dmg-layout.py MOUNT_POINT PACKAGE_NAME BACKGROUND_NAME')
    mount, package_name, background_name = sys.argv[1:]
    background = os.path.join(mount, '.background', background_name)
    if not os.path.isfile(background):
        raise SystemExit('background is missing: %s' % background)

    bwsp = {
        'ShowStatusBar': False,
        'WindowBounds': '{{180, 180}, {700, 420}}',
        'ContainerShowSidebar': False,
        'PreviewPaneVisibility': False,
        'SidebarWidth': 0,
        'ShowTabView': False,
        'ShowToolbar': False,
        'ShowPathbar': False,
        'ShowSidebar': False,
    }
    icvp = {
        'viewOptionsVersion': 1,
        'backgroundType': 2,
        'backgroundColorRed': 1.0,
        'backgroundColorGreen': 1.0,
        'backgroundColorBlue': 1.0,
        'backgroundImageAlias': mac_alias.Alias.for_file(background).to_bytes(),
        'gridOffsetX': 0.0,
        'gridOffsetY': 0.0,
        'gridSpacing': 100.0,
        'arrangeBy': 'none',
        'showIconPreview': True,
        'showItemInfo': False,
        'labelOnBottom': True,
        'textSize': 12.0,
        'iconSize': 80.0,
        'scrollPositionX': 0.0,
        'scrollPositionY': 0.0,
    }

    store = os.path.join(mount, '.DS_Store')
    with DSStore.open(store, 'w+') as d:
        d['.']['vSrn'] = ('long', 1)
        d['.']['icvl'] = ('type', b'icnv')
        d['.']['bwsp'] = bwsp
        d['.']['icvp'] = icvp
        d['.']['pBBk'] = mac_alias.Bookmark.for_file(background)
        # Coordinates follow the installer and documentation sections of the backdrop.
        d[package_name]['Iloc'] = (498, 145)
        d['README.md']['Iloc'] = (416, 326)
        d['LICENSE.txt']['Iloc'] = (580, 326)
    print('layout: %s' % store)


if __name__ == '__main__':
    main()
