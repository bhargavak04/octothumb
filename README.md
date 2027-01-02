<p align="center"><img src="art/octothumb.png" width="150" alt="An octopus, the Octothumb mascot"></p>
<h1 align="center">Octothumb</h1>
<p align="center">Play Android games on a Mac with keyboard and mouse. Made first for Free Fire MAX.</p>
<p align="center"><a href="https://github.com/bhargavak04/octothumb/releases/latest"><b>Download for Mac</b></a></p>

![The key editor: labels over the game, and a panel with taps, swipes, a joystick and scripts](art/editor.png)

- **The mouse locks itself** when a Free Fire match starts, and comes back when you open a menu.
- **Ready-made Free Fire keys:** joystick, sprint, aim, fire, scope, gloo wall, loot and menus.
- **Your own keys:** a visual editor, scripts, and separate keymaps for each game.
- **Any game:** the Play Store and Android's settings are one key away.
- **Aim that fits your mouse:** it measures how the game turns and works out your speed.
- **Nothing hidden:** no root, no changes to games, and it never pretends to be a phone.

This is an early version, tested on one Mac so far (M4, 16 GB, macOS 27). Free Fire MAX ran at 60 pictures a second there.
It is not made by or connected to Google or Garena.

## Install

You need a Mac with Apple silicon, macOS 14 or newer, and about 20 GB of free space. 16 GB of memory is best.

1. Download `Octothumb.zip` from [the latest release](https://github.com/bhargavak04/octothumb/releases/latest), open it, and move Octothumb to Applications. Or build it yourself: `scripts/build.sh`.
2. Open it. If macOS says it can't check the app, open System Settings > Privacy & Security and click Open Anyway. The app has no paid Apple signature yet.
3. Read Google's terms, and if you accept them, click Download Android. It is 2.3 GB, once. You can quit half way; it goes on where it stopped.
4. The Play Store opens on Free Fire MAX. Sign in with your Google account and install it.

Google's terms say these Android files are meant for developing apps. Octothumb doesn't contain them: each person downloads them from Google and decides for themselves.
Android, your games and your keymaps are in `~/Library/Application Support/Octothumb`. Deleting that folder removes everything, including game logins.

## Free Fire keys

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

## Speed and picture

- **Memory** (Android > Memory): how much of the Mac's memory Android gets, up to half. Automatic is 4 GB, or 3 GB on Macs with less than 16. A new amount needs a restart, and the app offers one.
  Android uses about 4 GB on top of this, so choose less if the whole Mac gets slow.
- **Clips** (Clips > Keep the Last 30 Seconds): when something good happens, press B while playing, or choose Clips > Save Clip. The last 30 seconds are saved with the game's sound as a video in Movies > Octothumb. Other players' voices in the game are in it, but not your microphone or other Mac sounds. It is off at first. If your keymap uses B, use the menu.
- **Resolution** (Android > Resolution): 720p, 900p (usual) or 1080p. 1080p is sharper; 720p is less work for the Mac. Your keys stay where they are, and in Free Fire the aim keeps its speed. A change needs a restart, and the app offers one.
- **Sharper Picture** (Window > Sharper Picture): enlarges the game with Apple's MetalFX. It looks a little crisper and adds about 4 ms of delay on an M4. It is off at first, and does nothing when the window is smaller than the game's picture.
- **Show Speed** (⌘I): pictures a second, how long a picture takes from Android to your screen, and the longest gap in the last two seconds. 60 fps means gaps of 17 ms; a gap over about 50 ms is a stutter you can feel. It says "still picture" when nothing moves.
- **Other Android apps** can stay open: if one uses the connections Octothumb normally takes, Octothumb picks others.
- **Microphone** (Android > Use Microphone): lets friends in your games hear you. It is off at first, and macOS asks you once. The game needs Android's permission too. Bluetooth headphones sound worse while their microphone is on, so the Mac's own may be the better pick.
- **Steady grass:** on Macs, Free Fire's grass can blink black on Standard and Ultra. A small add-on for the emulator makes the graphics card round its sums the same way every time. `steady/steady.c` explains it. It changes nothing in the game or in Android.

## When something goes wrong

- **Help > Save Report** makes one text file with Octothumb's last logs. Attach it to an [issue](https://github.com/bhargavak04/octothumb/issues) and say what happened, and when.
  It leaves out your name, your Mac's name and your logins. It does list the apps you opened in Android, so read it before you share it.
- **Updates:** when it opens, Octothumb asks GitHub for the newest version number and shows a button if there is one. It sends nothing about you and installs nothing by itself. To stop it, turn off Octothumb > Check When Opening.

## Other games and Android

- **Play Store** (⌘P): install any game. **Android Settings** (⌘,). **Home** (⇧⌘H): swipe up there for all apps. **Free Fire** (⌘G).
- **Each game has its own keymaps.** Octothumb sees which game is in front and uses the keymap that game had last time.
- A new game starts with no keys. Press ⌘E and add taps, swipes, a W A S D joystick, or scripts.
- The keys you mapped work all the time in those games, and the others type as usual. ⌘J turns game keys off for a moment, for a chat say.
- Automatic mouse lock knows only Free Fire's buttons. In another shooting game, press `` ` `` to lock and release the mouse.
- Some games refuse emulators, and bank apps often do. Octothumb never hides what it is. Games made for an upright phone are not tested.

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
Start an empty one, duplicate, rename, reset, import or export keymaps from the "…" menu. They are files in `controls/mine`, in Octothumb's folder.

## Scripts

A script does a list of steps from one key. Add one from the panel, and use "Add a tap by clicking the game" to fill it in.
Positions are percentages of the screen, times are milliseconds.

    tap 50 50
    wait 100
    tap 60 50

Steps: `tap x y [ms]`, `wait ms`, `swipe x y x y [ms]`, `touchDown n x y`, `touchMove n x y`, `touchUp n`, `loop n`, `loopEnd`.
Garena may treat scripts that give an edge in a match as cheating. Check its rules before using one there.

## For developers

- `scripts/build.sh` builds the app, and with `--release` a zip to share. `scripts/test.sh` checks everything that works without Android.
- To keep Android somewhere else, set `OCTOTHUMB_HOME` to a folder.
- `app/`: `Home` knows where everything is, `Setup` downloads Android, `Emulator` starts it, `GRPC` and `Protobuf` talk to it, `ScreenView` draws, `Controls` turns keys into fingers, `Logs` keeps the logs and makes reports, `Updates` looks for a new version,
  `KeysOverlay`, `Editor` and `EditorPanel` are the key editor.
- `logs/app.log` gets a speed line every 5 seconds. The logs of the last 10 starts are kept.

## Licence

[MIT](LICENSE): use it, change it and share it, as long as you keep the licence text. It covers Octothumb's own code, not Android or any game.
