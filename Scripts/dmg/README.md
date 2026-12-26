# The disk image's window

`Scripts/make-dmg.sh` uses three finished files from this folder: the picture (`background.png`, and `background@2x.png` at twice the size) and the window's layout (`DS_Store`). You need this page only to change them.

1. **Picture:** change `background.html`, then export it twice with a Chromium browser. `CHROME` is its program file.

   ```sh
   "$CHROME" --headless --hide-scrollbars --window-size=680,400 --force-device-scale-factor=1 \
     --screenshot=Scripts/dmg/background.png "file://$PWD/Scripts/dmg/background.html"
   "$CHROME" --headless --hide-scrollbars --window-size=680,400 --force-device-scale-factor=2 \
     --screenshot=Scripts/dmg/background@2x.png "file://$PWD/Scripts/dmg/background.html"
   ```

2. **Layout:** the window's size and the places of the icons are at the top of `layout.py`. They have to fit the picture. Run it as its first lines say, also after changing the picture.
