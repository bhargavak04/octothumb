# Octothumb

Plays Android games on a Mac with keyboard and mouse. Made first for Free Fire MAX.
Early version, for this Mac only: it needs Apple silicon, macOS 14 or newer, and the Android files in `.sdk`.

Open `Octothumb.app`. You can move it to Applications; keep the octothumb folder where it is. It starts Android, then Free Fire.
The first time, and after every rebuild, macOS asks if it may use the Downloads folder. Click Allow, or Android can't start.

| Key | Does |
|---|---|
| W A S D | move |
| Shift | sprint: press once to start, again to stop |
| Mouse, left click, right click | aim, fire, scope |
| Space, C, Z | jump, crouch, lie down |
| R, 1, 2, 3 | reload, weapon slots |
| E, 4 | gloo wall, medkit |
| G, Q | grenade, skill |
| F | open or use: crates, shops, doors |
| J, H | pick up the first or second item in the list under the guns |
| Tab, M | backpack, map |
| T, V | quick chat, mark a place |
| `` ` `` or F1 | lock or release the mouse |
| ⌘E, ⌘K | edit keys, show keys |
| ⌘= and ⌘- | aim faster, aim slower |
| ⌘L | automatic mouse lock on or off |

## Menus

When a menu covers the middle of the screen, the mouse is freed so you can click. It locks again when the menu closes.
Esc closes most menus. If a menu isn't noticed, press `` ` ``, or make its key an "Open a menu" key in the editor.

## Your own keys

Press ⌘E, with the button you want visible in the game. Every change is saved at once, and ⌘Z undoes it.

- **Add:** pick a kind in the panel, click the game, then press a key. Double-clicking the game adds a tap.
- **Change:** click a label, then press a key. If another button has that key, the two swap. The panel shows the rest: name, kind, speed, position.
- **Move:** drag the label. **Remove:** click it and press Delete.
- **Mac keys:** ⌘, ⌥, ⌃ and ⇧ work too. For ⌘, press it and let go. While you play, a mapped ⌘ is only a key, so ⌘Q can't quit.
  macOS keeps a few for itself: ⌘Space (Spotlight), ⌘Tab, and ⇧⌘3, 4 and 5 (screenshots).
- **Get 60 pictures a second:** in Free Fire, open Settings > Display, set High FPS to High and turn on Experimental Frame Rate Boost. It makes the camera turn 1.5 times as far, so set up your mouse afterwards.
- **Back to the gun after a gloo wall:** the Weapon slot 1 key does it, also with Smart Throw off.
- **X and Y sensitivity:** open Edit Keys and look under Mouse. X is left and right, Y is up and down. ⌘= and ⌘− change both together.
- **Set up your mouse:** press ⌘U in Training. Octothumb measures how far the game turns, you swipe three times as far as a half turn
  should take, and it works out the aim speed. Do it again after changing the mouse, its DPI or the game's General sensitivity.
- **Aim:** click the Aim label for its speed, up-and-down speed, and the key that locks the mouse.

Kinds: tap, hold, repeated tap, fire and aim, free look, open a menu, swipe, zoom in, zoom out, script.

**Keymaps:** the Default keymap never changes. Your first edit makes a copy called "My keys".
Duplicate, rename, reset, import or export keymaps from the "…" menu. They are files in `controls/mine`.

## Scripts

A script does a list of steps from one key. Add one from the panel, and use "Add a tap by clicking the game" to fill it in.
Positions are percentages of the screen, times are milliseconds.

    tap 50 50
    wait 100
    tap 60 50

Steps: `tap x y [ms]`, `wait ms`, `swipe x y x y [ms]`, `touchDown n x y`, `touchMove n x y`, `touchUp n`, `loop n`, `loopEnd`.
Garena may treat scripts that give an edge in a match as cheating. Check its rules before using one there.

## For developers

- `scripts/build.sh` builds the app. `scripts/test.sh` checks the controls without Android.
- `app/`: `Emulator` starts Android, `GRPC` and `Protobuf` talk to it, `ScreenView` draws, `Controls` turns keys into fingers,
  `KeysOverlay`, `Editor` and `EditorPanel` are the key editor.
- `logs/app.log` gets a speed line every 5 seconds.
