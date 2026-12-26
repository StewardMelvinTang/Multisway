"""Write the disk image's window (size, icon places, picture) as Scripts/dmg/DS_Store, without asking Finder.

    python3 -m venv /tmp/layout && /tmp/layout/bin/pip install ds-store==1.3.4 mac-alias==2.2.4
    /tmp/layout/bin/python Scripts/dmg/layout.py
"""
import pathlib, shutil, subprocess, sys, tempfile
from ds_store import DSStore
from mac_alias import Alias

VOLUME = 'Multisway'                          # the picture is found by this name, so the final image must have it too
WINDOW = (680, 400)                           # as large as the picture, in points
APP, APPLICATIONS = (170, 182), (480, 182)    # the middle of each icon, from the picture's top left corner
ICON, TEXT = 128, 13
CORNER, TITLE_BAR = (200, 300), 28            # the window's lower left corner on the screen

here = pathlib.Path(__file__).parent
mounted = pathlib.Path('/Volumes') / VOLUME
if mounted.exists():
    sys.exit(f'{mounted} is in use. Eject it first.')
run = lambda *command: subprocess.run(command, check=True, capture_output=True)
with tempfile.TemporaryDirectory() as work:
    source, image = pathlib.Path(work) / 'source', f'{work}/layout.dmg'
    (source / '.background').mkdir(parents=True)
    run('tiffutil', '-cathidpicheck', here / 'background.png', here / 'background@2x.png', '-out', source / '.background/background.tiff')
    run('hdiutil', 'create', '-volname', VOLUME, '-srcfolder', source, '-fs', 'HFS+', '-format', 'UDRW', image)
    run('hdiutil', 'attach', '-readwrite', '-noautoopen', '-nobrowse', image)
    try:
        with DSStore.open(str(mounted / '.DS_Store'), 'w+') as store:
            window = store['.']
            window['vSrn'], window['icvl'] = ('long', 1), ('type', b'icnv')
            window['bwsp'] = dict(
                ShowStatusBar=False, ShowToolbar=False, ShowTabView=False, ShowPathbar=False, ShowSidebar=False,
                ContainerShowSidebar=False, PreviewPaneVisibility=False, SidebarWidth=0,
                WindowBounds='{{%d, %d}, {%d, %d}}' % (*CORNER, WINDOW[0], WINDOW[1] + TITLE_BAR))
            # Finder also writes a bookmark of the picture ("pBBk"). It belongs to one image only, and macOS 27 then
            # shows no picture in any other. Without it the alias below is used.
            window['icvp'] = dict(
                viewOptionsVersion=1, backgroundType=2,
                backgroundImageAlias=Alias.for_file(str(mounted / '.background/background.tiff')).to_bytes(),
                backgroundColorRed=1.0, backgroundColorGreen=1.0, backgroundColorBlue=1.0,
                gridOffsetX=0.0, gridOffsetY=0.0, gridSpacing=100.0, arrangeBy='none', showIconPreview=False,
                showItemInfo=False, labelOnBottom=True, textSize=float(TEXT), iconSize=float(ICON),
                scrollPositionX=0.0, scrollPositionY=0.0)
            places = {'Multisway.app': APP, 'Applications': APPLICATIONS,
                      # Below the window, for people who show hidden files.
                      '.DS_Store': (330, 800), '.VolumeIcon.icns': (480, 800), '.background': (180, 800), '.fseventsd': (330, 950)}
            for name, place in places.items():
                store[name]['Iloc'] = place
        shutil.copyfile(mounted / '.DS_Store', here / 'DS_Store')
    finally:
        run('hdiutil', 'detach', '-force', mounted)
print('Wrote', here / 'DS_Store')
