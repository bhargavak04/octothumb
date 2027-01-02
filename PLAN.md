# Octothumb: plan

*The name: an octopus with a thumb for every button. Each key press becomes an extra thumb on the screen. Written 2026-12-31. Status: **first playable version built (milestones 2 to 5); made for others too, see the end**.*

## Test results so far (31 December 2026)

- Free Fire MAX 2.136.1 installs from the Play Store, and a full Clash Squad match was playable on Standard graphics.
- Android cold boot: 14 to 23 s. Memory after a match: 5.3 GB (target was under 5 GB). Lobby: steady 30 FPS. Match (ANGLE, Standard graphics): 30 FPS almost throughout, with a few freezes of 0.5 to 0.9 s, mostly near the start.
- **Grass blinking: cause found, fixed in 0.4.** Free Fire draws each plant twice, first in solid black (depth only), then in colour. The colour pass also works out the shadow position, and Apple's graphics compiler then regroups the sum and rounds the depth differently, so the colour is rejected and the black stays. That is why ANGLE, KosmicKrisp, Apple's OpenGL and Avo all showed it. `steady/steady.c` is loaded into the emulator and adds `invariant gl_Position` to every vertex program. Outside the game, with the game's own two programs: black in 294 of 300 clumps before, 0 after. Confirmed in a real match on 1 January 2027. History:
- Tried MoltenVK for the grass: all menus and buttons disappear, so it is not usable. Grass was not checked on it.
- Android's saved state breaks when the driver changes, so we always start fresh.
- Now testing for the grass: Free Fire MAX without ANGLE (Android setting `angle_gl_driver_selection_values` = `native`). Lobby and buttons draw correctly at 30 FPS. **Grass still blinks black**, so ANGLE is not the cause. Not yet known whether the cause is the emulator, the Mac's GPU or the game; next tests are the game's Smooth graphics setting, then the same map in BlueStacks Air.
- Grass recording (`logs/grass/blink2.mp4`, first 2.3 s, no ANGLE): whole clumps switch between black and normal at random on every frame, while the shapes stay correct. Another spot seconds later drew normally. This suggests each clump sometimes reads a garbage or unset lighting value. Not proven.
- Do grass tests in Training or a custom room: Free Fire showed an "intentionally losing the match" warning during a test match.
- **Workaround: set Free Fire's Graphics to Smooth.** A play test confirmed the grass does not blink there. It blinks on Standard. No longer needed from 0.4.
- **Resolution: 720p, 900p or 1080p.** Keymaps, aim and buttons always count on a 1600x900 map, and `Emulator.pixel` turns that into real pixels. Free Fire turns by real pixels (one full turn: 4383 steps at 720p, 3508 at 900p, 2931 at 1080p), so `Controls.speed` evens it out. The dots per inch stay at 320: when they changed too, Google Play fetched parts of itself again and prepared them during the game, which cost a slow Mac two minutes of stutter. With a fixed 320, the curve and the wake-up distance also count in real pixels, and `Controls.shrink` handles that. In the practice room on an M4, all three ran at 60 with no gap over 21 ms.
- **Microphone: works from 0.4.** It needed four things: `hw.audioInput=yes` for the phone, a macOS permission text in Info.plist, the player's OK in macOS, and `setMicrophoneState` on the control channel, because the emulator sends silence otherwise. Switch: Android > Use Microphone, off at first.
- 23:23 to 23:34, no ANGLE, High FPS (matches, menus and Training mixed): 58.5 to 60 FPS each minute, a few freezes up to 0.47 s, memory peak about 5.1 GB, no heat warning. Still to do: a 30-minute session, a real input-delay test, and confirming sound.
- 60 FPS works: without ANGLE, the first two minutes of a match held 59 to 60 FPS, with three freezes of 0.1 to 0.4 s near the start. Memory 4.7 GB. Not yet tested at 60 with ANGLE on.
- Undo note for the ANGLE test: Undo: `adb shell settings delete global angle_gl_driver_selection_pkgs` and the same for `angle_gl_driver_selection_values`, then restart the game.

### Milestone 1: start with no window

- `node launcher/start.mjs` boots Android with no window in 15.0 s (one run). `--window` shows Google's window for playing. Ctrl+C shuts down cleanly in about 3 s.
- Memory: 2.6 GB after boot, 3.8 GB in the Free Fire lobby. The lobby draws correctly and runs at 60 FPS with no window.

### Milestones 2 to 5: our own app (1 January 2027)

- `Octothumb.app` shows Android in our own window. No outside libraries. Controls are written in Swift, not JavaScript, so there is no extra layer adding delay.
- Android's screen is now 1600x900 landscape, so nothing needs rotating. The old settings are in `logs/config-portrait.ini`.
- Pictures through shared memory: 60 FPS, about 2 ms old on arrival. Through the network channel: 19 FPS. The shared memory name must match exactly on both sides, including the slash.
- Our window: 60 FPS in the lobby and Training. A picture is typically 6 to 16 ms old when it reaches the display.
- Key press to changed picture: median 65 ms (56 to 77, 20 presses), before the display. BlueStacks Air not compared yet.
- Memory: Android 4.5 GB plus our app 0.12 GB.
- Tested in Training by sending touches: walk, turn, jump, sprint, crouch. Tested with a pretend Android: diagonals, four fingers at once, scripts. Match detection was right on 33 saved screenshots and live in Training.
- Not tested yet: a real player's hands, fire, scope, reload, weapon slots, gloo wall, medkit, sound, a full match, scripts inside the game. There is no key for picking up or opening doors yet.

### The stuck joystick, and firing while aiming (1 January 2027)

Both showed up in the first play test; the stuck joystick is also in BlueStacks. All reproduced in Training.

- **The game's rule:** the first finger to land on the right side turns the camera, whatever button it lands on. Any other finger there is spare. A spare finger that enters the left half (x < 800) is taken for the movement thumb, so the joystick jumps to it and sticks.
- **How it happened:** hold fire, then turn left. Our aim finger was spare and crossed the middle. Old code: stuck 10 of 10. New code: 0 of 10. BlueStacks probably has the same cause, but that is a guess; we can't see its code.
- **Fixes:** while fire is held, the fire finger itself aims, so there is no spare one. Aiming fingers stay at x 880 or more. Scope, jump and the other buttons are short taps, because holding them also froze the camera.
- **W sometimes did nothing:** the thumb's landing and slide reached the game in one frame. Now 25 ms apart. Old code: dead in 7 of 9 tries. New code: 0 of 20.
- **Pointer appearing while firing:** the fire button moves under the finger, so our match check lost it. The check now skips a button while it is pressed and uses the settings gear instead (limit 0.40; at most 0.10 outside a match, at least 0.64 in one).
- **Known limit:** on a very long turn while firing, the finger runs out of room and fire is lifted and pressed again. A single-shot gun would fire one extra shot.

- **Sprint:** the thumb must slide up to the running icon (y 428). Stopping at 478, as before, did nothing. If it lifts up there, the game runs on by itself, so it slides back first. Tapping the icon also works, but only while standing still. So Shift taps it when standing and slides when W is held; one press starts, the next stops.

### Key editor, menus and loot (1 January 2027)

- The editor has BlueStacks' control types that matter for Free Fire, plus keymaps. Left out: tilt, MOBA pads, rotate, edge scroll.
- Small menus, such as the Training weapon crate, leave the fire button and the settings gear visible. The app now also looks for
  the quick chat button, which those menus cover: 0.00 with the menu open, at least 0.67 over 1,000 pictures while turning around.
  The chat panel's own X button is a second sign that a menu is open.
- Tested with real key events in Training: F opens the crate and frees the mouse, a click takes a gun, and X or Esc locks it again. The same for the backpack and chat.
- The places of the loot list, grenade and skill come from the game's own layout screen (HUD 3). Not tried on real loot yet: dropped items vanish in Training.
- Not tried: the Clash Squad shop and Battle Royale vending machines with this version.

## What you asked for

| Question | Your answer | What it means |
|---|---|---|
| Main goal | **Free Fire, smooth, with BlueStacks-level controls** | Everything below is judged by this one game first |
| Must-have feature | Joystick, aim, fire, scripts, automatic mouse lock | The first real feature, and the part you write |
| Who for | Open source, for others | We publish our code only, never Google's files |
| Platforms | Mac first, Windows later | Mac-only code stays in one thin layer |

## Recommendation

**Build a small Mac app on top of Google's Android Emulator. Do not write an engine.**

An *engine* here is a virtual machine (a pretend computer that Android boots on) plus a graphics translator (turns Android's drawing commands into Mac ones). It is like wanting a better browser: you build on Chromium, you don't rewrite V8 and Blink. The engine is years of work for a team. The window, key mapping and setup are where a small project can be better.

**You should know that this app already exists.** [Gawport](https://github.com/mmadwn/gawport) (MIT licence, one developer, first published 6 December 2026) uses the same design: Google's emulator, its own Mac window, key mapping, gamepad and several devices. So "the first one" is not a good reason to build Octothumb. Learning is. The plan is:

1. Build a *small* version ourselves, so you understand every part.
2. Compare it honestly with Gawport at milestone 6.
3. Then choose: continue Octothumb, or bring what you learned to Gawport as a contributor.

Gawport says it was only tested on an M5 with macOS 26.5. A careful test report from your M4 with macOS 27.3 could be your first open source contribution.

## Free Fire: what we need to match

| Control | What the player sees | How it works underneath |
|---|---|---|
| Joystick | W A S D moves | One pretend finger drags the on-screen stick |
| Aim, pan and shoot | Mouse turns the camera, cursor hidden | A second finger drags an empty part of the screen. When it runs out of room it must lift and restart without a visible jerk. **This decides how good aiming feels** |
| Fire, scope, jump, crouch, reload, gloo wall, heal, grenade | One key or click each | One finger per button, all able to be down together |
| Sensitivity | Separate X and Y values | Multiply the mouse movement (BlueStacks starts at 0.40) |
| Free cursor | F1 toggles, another key frees it while held | Lift the aim finger, show the cursor |
| **Automatic mouse lock** | Cursor appears when a menu opens, locks again when it closes | We look at the picture we already receive: fire button visible means playing, not visible means menu |
| Control editor | Drag controls around the screen, save per game | A JSON file with a visual editor on top |
| **Scripts** (many players say "macros") | You write a short list of taps and bind it to one key | A tiny language: we read each line and send the touches in order |

**The gap worth filling:** BlueStacks calls the automatic mouse lock [Smart Controls](https://support.bluestacks.com/hc/en-us/articles/11055358500109) and documents it for its Windows version. Its [Mac page for Free Fire](https://support.bluestacks.com/hc/en-us/articles/32678462132237) only mentions pressing F1. Those pages are from December 2024, so check the current app. Gawport has aim lock, stick, gamepad and macros, but its aim lock is switched by a key and it has no ready-made Free Fire layout.

### Scripts

This copies BlueStacks' [Script control](https://support.bluestacks.com/hc/en-us/articles/360060081652). Positions are percentages of the screen, so a script works at any window size. BlueStacks' own Free Fire example opens the bag and frees the mouse with one key:

```
tap 8 72        # tap the bag button (example position)
exitShoot       # unlock the mouse
```

- **First set:** `tap`, `wait`, `swipe`, `keyDown`, `keyUp`, `enterShoot`, `exitShoot`, `toggleShoot`, `# comments`
- **Later:** `touch`, `loop` / `loopEnd`, `onRelease`, `abort`, `text`, `mouseDown` / `mouseUp` / `mouseMove`, `mouseWheel`

Using the same command names means people can bring simple BlueStacks scripts with them. In JavaScript terms, a script is an array of steps run with `await` between them.

### Garena's rules

- **Free Fire allows emulators.** It recognises them, marks those players with an icon, and puts them in their own ranked pool ([BlueStacks' November 2026 guide](https://www.bluestacks.com/blog/game-guides/free-fire-battlegrounds/ff-ben-10-emulator-guide-en.html)). They are also left off the leaderboards. We want to be recognised like this, and we never hide.
- **Scripts: the feature is fine to build; using it in matches carries a risk.** That same BlueStacks guide says Garena treats macros that give an edge in a match as cheating and can ban for them. It is talking about its recorded-tap macros, and does not say whether a script like the bag example counts. Garena's [own page](https://support-freefireind.garena.com/ind/articles/ind_anti-hack_faq) bans "unauthorized third-party programs" and does not name scripts. So we ship the script tool with an empty list and a short note, and the player decides.
- Install Free Fire only from the Play Store. Garena warns that copies from elsewhere can lead to bans. So we need Google's image *with* Play Store.
- Test with a new guest account, never your main one.
- We don't touch the game's files, memory or network traffic. The mouse lock only looks at the picture on screen.

## What exists

| Option | Verdict |
|---|---|
| [Google's Android Emulator](https://developer.android.com/studio/releases/emulator) | **Use it.** Runs on Apple silicon, 3D goes to the Mac's GPU, and other programs can control it. Stable version today: 37.3.10 |
| QEMU (general virtual machine) | Google's emulator is already built on it. Plain QEMU lacks the Android graphics parts |
| Apple Hypervisor framework | The low-level Mac feature that runs guest code at near full speed. The emulator uses it for us |
| Apple Virtualization framework | Higher level and easy for Linux, but no 3D graphics for non-Mac guests |
| [Cuttlefish on Mac](https://engineering.fb.com/2026/11/13/android/cuttlefish-on-mac/) (Meta, Nov 2026) | Promising and open, but it is patches for people who build Android themselves. Watch it |
| Waydroid | Needs Linux. No working 3D route on a Mac found |
| [scrcpy](https://github.com/Genymobile/scrcpy) | Mirrors a device by encoding video, which adds delay. Good fallback, and good code to read |
| [Mac.apk](https://github.com/kksimp/Mac.apk) (AGPL) | Runs Android apps with no virtual machine, so much lighter. Asphalt Legends is listed as playable. Worth trying before any emulator |
| [BlueStacks Air](https://support.bluestacks.com/hc/en-us/articles/32272913555597-System-specifications-for-installing-BlueStacks-Air) | Free to use, closed source, already on Apple silicon with key mapping, gamepad and multi-instance. The bar to compare with |

## Hard limits

- **Zero lag is impossible; lag you cannot feel is the goal.** Every emulator adds some delay between a click and the picture. We measure it next to BlueStacks Air.
- **Free Fire allows emulators, but we have not seen it run on this one.** Google's emulator is a different program from BlueStacks, so crashes or graphics problems are possible. That is why it is the first thing we test.
- **"Runs every game" is not a promise we can make.** Some games refuse emulators, and accounts can be banned.
- **We never hide that this is an emulator,** and we never work around anti-cheat or integrity checks. If a game says no, it goes on a "not supported" list.
- **Play Integrity** is Google's check that a device is genuine. The [label for emulators](https://developer.android.com/games/playgames/integrity) is currently limited to Google Play Games on PC. Expect many bank apps and some games to refuse.
- **Google's licence.** The [SDK terms](https://developer.android.com/studio/terms) allow use "solely to develop applications" and forbid redistribution. Building and testing our own app is the comfortable case. Playing Free Fire on it, even in our test, is less clear, so read the terms and decide for yourself. Publishing a *game player* that relies on the SDK is a grey area, even if each user downloads it from Google. This is not legal advice; it is a gate before release (milestone 7).
- **Open source and Play Store pull apart.** Free Fire has to come from the Play Store, which exists only in Google's own image. We can never ship that image; each user would download it from Google.
- **ARM only.** Your Mac and most modern Android apps are both ARM 64-bit, so app code needs no translation. Apps that are 32-bit only or x86 only will not run.
- **The "Mac translator" part is graphics:** Android's Vulkan or OpenGL drawing becomes Apple's Metal. The emulator already does this, at some cost in speed and visual bugs. Translating a whole Android app to a Mac app, as Mac.apk does, is years of work, and its tested-apps list has no Free Fire.
- **Your Mac:** no fan, so speed drops as it heats up. With 16 GB, giving Android 3 to 4 GB means closing Chrome, Cursor and Genshin. One device at a time.

## Design

```
 Your keyboard ─► Mac window (Swift) ─► keymap.js ─► touches ─┐
                       ▲                                      ▼
                       └──── frames (shared memory) ──── Google's emulator
                                                         (no window of its own)
```

- **Mac window: Swift + Metal,** kept thin. I write it and explain it. Electron would feel familiar but loads a whole browser, and memory is what you are short of.
- **Key mapping: plain JavaScript,** written by you. macOS has a JavaScript engine built in (JavaScriptCore), so no Electron is needed. You can test it with Node, and it can move to Windows unchanged. *This is my design idea and still needs a speed test.*
- **Control channel: gRPC,** which is like `fetch()` with typed functions. The emulator offers `sendTouch`, `sendKey` and `streamScreenshot`. Google calls it experimental, so we pin one emulator version.
- **Frames: shared memory,** one block of RAM both programs can see, so no copying through a network socket.

## First version

In: Free Fire from the Play Store in our own window, joystick, aim, fire and the other buttons, F1 free cursor, automatic mouse lock, simple scripts.

Later: visual control editor, gamepad, the remaining script commands. Out: several devices, Windows.

## Milestones

| # | Result | Your part |
|---|---|---|
| 0 | **Go or no-go:** Free Fire opens in Google's emulator and plays one training match. We measure FPS. No code of ours yet | Sign in to the Play Store and make the guest account yourself |
| 1 | Android starts from our script with no window; we measure boot and memory | Write the "is it booted yet?" polling loop |
| 2 | Android in our own window; typing works | Convert a click in the window to an Android screen position |
| 3 | Joystick, aim and fire work in Free Fire training mode | Write `joystick()`: keys in, finger position out |
| 4 | Automatic mouse lock | Write `isPlaying()`: is the fire button on screen? |
| 5 | Scripts: bind a list of taps to one key | Write `runScript()`: go through the lines, tap or wait |
| 6 | Compare with BlueStacks Air and Gawport on this Mac; **decide: continue Octothumb, or bring Free Fire controls, mouse lock and scripts to Gawport** | Make the decision |
| 7 | Before any release: settle the licence question | Approve the route |

**If milestone 0 fails** (Free Fire won't start or runs badly), we look for the cause first. If it can't be fixed honestly, you would play Free Fire in BlueStacks Air, and Octothumb would continue only as a learning project with open source games.

## What we measure

| Measure | First target |
|---|---|
| Cold boot (start to `sys.boot_completed`) | under 30 s, median of 5 |
| Smoothness in Free Fire training mode | 60 FPS, with 95% of frames within 20 ms |
| Same after 20 minutes (heat) | at least 80% of the starting FPS |
| Extra memory | under 5 GB total with Android at 3 GB |
| Click to visible shot | no worse than BlueStacks Air on this Mac |
| Mouse lock switching | under 0.2 s after a menu opens or closes |

These targets are guesses until milestone 1. For reference, Gawport reports a 12 s cold boot and 60 FPS in a Godot demo on an M5 Mac.

## Milestone 0: what I would download

From Google's servers, only after you accept Google's SDK terms yourself:

| Item | Download |
|---|---|
| Android Emulator 37.3.10 (Apple silicon) | 421 MB |
| Android 16 image with Play Store (ARM64) | 1,887 MB |
| Platform tools (`adb`, the remote control for Android) | 17 MB |
| **Total** | **about 2.3 GB, plus Free Fire itself** |

Allow about 20 GB of disk once running (an estimate; 75 GB is free). Everything goes in this folder. The emulator may still leave a few small settings and cache files in your home folder. No Android Studio, and nothing on the external SSD.

## Open risks

1. Emulator 37.3.10 on macOS 27.3 is untested by us. Milestone 0 answers this cheaply.
2. Google is [replacing the engine](https://developer.android.com/studio/releases/emulator) with a new one and could change the control channel.
3. The Air may slow down from heat in long matches. We measure 20 minutes, not just the first two.
4. Free Fire updates can move buttons and break the layout or the mouse lock check.
5. Garena can change its emulator rules at any time.
6. Gawport may simply stay ahead. That is fine: contributing is a planned outcome, not a failure.

## Aiming, measured 1 January 2027

- Sideways, Free Fire turns `1 + distance / 95` times as much per pixel, where distance is how far the finger is from where it landed. Up and down is even.
- It ignores slow movement within about 16 px of the landing place, and any movement in the same picture as the landing. `Controls.look` evens all this out.
- One full turn is about 3,930 even steps at General 65. Left and right laps agree within about 2%.
- **Solved (1 January 2027): only about 30 new pictures a second in Training.** It is a limit inside the game, not a slow Mac. In Free Fire: Settings > Display > High FPS "High" alone still gives 30; "Experimental Frame Rate Boost" On gives 60 (checked off and on several times, on Standard and Ultra). Only measured in Training, not in a full match.
- With the boost on, the camera turns 1.5 times as far for the same movement, sideways, up and down alike, and the curve keeps its shape (one full turn: about 2,665 even steps instead of 3,980). So divide the aim speed by 1.5, or run the mouse setup (Cmd U) again.
- Our log's "fps" also counts repeated pictures, so don't use it to judge smoothness.

**1 January 2027, 14:12 to 14:41, app in Applications, boost on, Ultra:** 28 minutes open, about 9 of them in the match view. 5-minute averages 59.8 to 60.0 pictures a second (repeated ones counted), 95% of gaps within about 17.5 ms, one freeze of 0.65 s. No slowdown towards the end and no heat warning.

**Gloo wall with Smart Throw off (1 January 2027, measured in Training's Gloo School):**
- Q as "drag" slid off the button while the mouse moved, and waited for the jump tap: 4 of 11 while jumping. As a plain tap: 17 of 17. So items are taps, and only Fire follows the mouse.
- With an item in the hand, the last gun waits in the big card ("Tap to Switch"), not in the small boxes.
- The game refuses to switch for about 0.3 s, at times longer, after an item is taken out. One tap worked 3 of 10 times; tapping again every 0.2 s while "Tap to Switch" shows worked 10 of 10. The mark is `itemMark` in the key files. It is English; in another language only the keys decide, without repeats.
- Not tested: a real match with guns in the boxes, grenades, and going from gloo wall to melee.

## Made for others (1 January 2027)

- Android, games, logins and keymaps now belong in `~/Library/Application Support/Octothumb`. An Android that is already in the project folder keeps working from there.
- `Setup` downloads three fixed versions from Google, checks each one's SHA-256, goes on after a broken connection, and puts files in place only when whole.
- Tested with the release app and a brand-new Android in a temporary folder: a half download continued from Google's server, first start 25 s, Play Store sign-in page, Settings, app list, then the whole folder moved and started again with its files intact.
- The app in front is read from Android's event log, so nothing has to keep asking. Each game's keymaps are in their own folder.
- Not tested: a real second Mac, an 8 GB Mac, clicking through the first screen by hand, installing another game from the Play Store, upright games.
- The licence is MIT. Google's terms stay a grey area (see Hard limits), so each person gets Android from Google and decides. Without a paid Apple Developer account, macOS warns people the first time.

## Clips (0.6, 2 January 2027)

- The video chip compresses each picture (`app/Recorder.swift`). About 50 MB stays in memory, and nothing is written until the player saves.
- Sound comes from the emulator's `streamAudio`, so macOS asks for no permission. Quiet clips are made louder when saved.
- Open: Android's sound got stuck once (1/15 of the samples, all silent) until the game was left and reopened. Cause unknown; not reproduced by heavy load, 75 seconds of recording, entering a room or 9 sound restarts. Unknown whether the speakers went silent too. `app.log` now says SOUND STUCK when it happens while recording.
- Speed, one after the other in the practice room: on 55.6, off 54.6, on 55.9 fps; key delay 90, 86, 79 ms. No cost that can be measured. The log showed 60 fps with it on once the Mac had cooled.
- Fixed: turning recording off could crash or freeze the app, because the video chip's session was closed while it still handed back pictures. The old code froze in 3 of 3 tests; the new one was turned off 1018 times without trouble, and `scripts/test.sh` now does it 80 times.
