# Monitor Match

[日本語](README.md)

A Mac app that lets the pointer cross straight from one display to the next.

When you move the pointer to the next display, it can come out at a different height, or stop at the edge and go no further. That's because macOS arranges displays without looking at their real size. Monitor Match shows a line on each screen. Move them until they join up straight, and the pointer crosses at the same height on your desk.

![Top: before. Bottom: after. Before, the pointer jumps to another height or stops at the edge. After, it goes straight across](docs/images/crossing-en.gif)

Paths calculated for two made-up displays, a 27-inch 2560 × 1440 and an 18.5-inch 1920 × 1080.

- Free and open source, in English and Japanese.
- It never asks for Accessibility, Input Monitoring or Screen Recording permission, and makes no network connections.
- Built for macOS 13 and later, but tried only on macOS 27.3.1 so far ([what has been tried](#what-has-been-tried)).

## Install

Run this line in Terminal:

```sh
curl -fsSL https://asrise.github.io/monitormatch/install.sh | sh
```

It downloads the latest version, checks its SHA-256, puts it in your Applications folder and opens it. Run the same line again to update. It never asks for administrator rights. You can read [install.sh](site/install.sh) before you run it.

Monitor Match is not notarized (checked by Apple before release). It still opens right away because macOS shows its warning for apps that carry a mark added by browsers, and `curl` doesn't add that mark.

To put the app somewhere else, write something like `MONITORMATCH_DIR="$HOME/Tools"` just before `sh`.

### Install from your browser

1. Download `MonitorMatch-(version).zip` from [Releases](https://github.com/ASRISE/monitormatch/releases/latest).
2. Open the zip and move Monitor Match to your Applications folder.
3. Open Monitor Match. The first time, macOS shows a warning and stops it, because it is not notarized.
4. Go to System Settings > Privacy & Security and scroll down to Security. Click **Open Anyway** (it may just say **Open**), and click it again if you are asked to confirm. The button works for about an hour after you try to open the app.
5. Enter your login password. From then on it opens normally.

[Apple describes the same steps](https://support.apple.com/guide/mac-help/mh40616/mac).

To check that the zip is intact, download the `.sha256` file next to it into the same folder and run `shasum -a 256 -c MonitorMatch-(version).zip.sha256`.

## Use

1. Open the app and click **Line Up** in its window.
2. A line appears on each screen. Move them until they join up straight, then let go. You can move either line, and grab it anywhere along its length. The arrow keys move the line on the screen the pointer is on, a little at a time, or more with Shift held down.

   Short lines are spaced evenly along the edge, only where both screens are present. When the displays are lined up, these join up too. For displays above and below each other the lines are vertical, and you match them left to right.

   ![Moving the blue line on each screen until the two join up straight](docs/images/line-near-en.png)

3. The new position takes effect as soon as you let go. Move the pointer to the other screen and its path shows as a thin trail. If the trail looks broken, move a line again. When it looks right, click **Done**.

![After letting go. The pointer's path shows as a thin trail across both screens](docs/images/done-near-en.png)

If one display is closer to you than the other, or tilted, the short lines at the ends may not meet even though the main line does. Drag the small dots on them until they do. The main line stays put. If the other end is off too, drag its dot as well. Line up again if you move your seat or a display.

**Undo** takes you back to where you started, however many times you moved the lines.

In the window's diagram, displays are joined by a light band only where the pointer can get across. A MacBook's screen has its keyboard half drawn below it. A blue line crosses each edge you have lined up. How many are left shows to the left of **Line Up**. The window also has switches for **Pointer correction** and **Start when I log in to my Mac**.

<img src="docs/images/window-en.png" width="560" alt="The Monitor Match window, with a diagram of the displays, the current status, a Line Up button and two switches">

Pointer correction keeps running after you close the window. Open the app again to bring the window back. Press ⌘Q to quit.

When you connect a display, the window opens by itself. If you have lined up that set of displays before, it goes away after about 5 seconds. The app you are using stays in front.

## Rearranging displays

You can change how your displays are arranged in the window's diagram, without opening System Settings.

Drag a display in the diagram. The edges it can attach to, and the place it will land, show in blue. It can go beside, above, below or diagonally from another display, or between two of them. The part of the edge the pointer will be able to cross shows in blue too.

<img src="docs/images/arrange-insert-en.png" width="560" alt="Dragging the laptop in the diagram to a place between two displays. The place it will land is blue">

The new arrangement takes effect when you let go, and the lines appear for any new edge. If you have lined up that edge before, the remembered result is used and no lines appear. **Undo** takes back the move and any lining up that followed it.

The window shows **Undo** only right after you rearrange or line up. It is gone once you close the window.

From the keyboard, press Tab to select a display, use the arrow keys to choose a place, then press Return. Your main display (the one with the menu bar) and your resolutions don't change.

## Three or more displays

The app takes you through the edges one at a time. Lines appear only on the two displays you are lining up, and the panel with **Done** names them. **Done** moves on to the next one. Press Esc to stop partway. The next time you click **Line Up**, only the remaining edges come up.

<img src="docs/images/window-partly-en.png" width="560" alt="A diagram of five displays. Only the two edges that are lined up have a blue line">

If moving one display would throw off another edge, the displays connected to it move along. Where that still can't work, the arrangement stays as it is and pointer correction alone lines up that edge.

## Displays of different sizes

When things appear at different sizes on two displays, arrangement alone leaves some mismatch. With a 27-inch 2560 × 1440 display next to an 18.5-inch 1920 × 1080 one, about 12 mm remains at the top and bottom even when the middle lines up.

Lining up also starts pointer correction on edges like this. As the pointer crosses, it moves to the spot at the same height on your desk. Where macOS would stop the pointer, it now passes if another display really is across from it on your desk.

![Top: macOS as usual. Bottom: with correction. Pointer paths calculated for two made-up displays](docs/images/trace-en.png)

- Correction works only while Monitor Match is running. Quit, and the pointer behaves as usual right away.
- To keep it on, turn on **Start when I log in to my Mac** in the window. To stop that, turn it off there or remove Monitor Match in System Settings > General > Login Items.
- To pause it, turn off **Pointer correction** in the window.
- Results are remembered for each combination of displays and resolutions. Correction stops when the combination changes and starts again when it comes back.

Correction and the trail read mouse movement only, never the keyboard.

## Quitting and removing

Press ⌘Q to quit. The pointer goes back to its usual behavior right away, and your displays stay arranged as you left them.

To remove the app, turn off **Start when I log in to my Mac**, quit with ⌘Q, and move the app to the Trash. Or turn off that switch and run this line in Terminal, which quits the app and deletes it:

```sh
curl -fsSL https://asrise.github.io/monitormatch/install.sh | sh -s -- --uninstall
```

Either way, its saved settings stay. To delete them too, run `defaults delete jp.asrise.monitormatch` in Terminal. You can change the arrangement in System Settings > Displays.

## What has been tried

On real displays, it has been used by one person, on one Mac running macOS 27.3.1, with two displays of different sizes side by side. In a log from a version before release, the pointer was moved 39 times. It was pulled back by 0.6 points at most, and moved again within 14 ms.

These have not been checked on real displays yet:

- Stacked displays, or three or more (in calculation only, 13 layouts have been checked, including rows and columns of three, L and T shapes, a two-by-two grid and five displays)
- Rearranging displays in the diagram
- Displays that are nearer, farther or tilted (checked only by calculating how they look from a seat)
- A MacBook's own screen with an external display (telling a MacBook apart, the camera notch, and opening and closing the lid were checked with made-up displays only)
- Showing the lines on a screen where another app is in full screen
- Intel Macs, and macOS 13 to 26
- Crossing while dragging a window or file, or with a game in front

Please [tell us what you find](https://github.com/ASRISE/monitormatch/issues/new?template=bug.yml), including when it just works.

## What it can't do

- Correction happens after a movement reaches the app. Right after crossing, the pointer may appear in the wrong place for a moment.
- While you move back and forth right on an edge, correction pauses. Once the pointer is 16 points away from the edge, it moves to the right height.
- The pointer still stops where a larger display has nothing beside it on your desk. If macOS lets it through there, it comes out at the nearest end of the other display.
- Correction does nothing while an app in front hides or locks the pointer, as games do.
- Edges you haven't lined up are not corrected.
- If a display is rotated slightly clockwise or counterclockwise, the pointer comes out in the right place, but its path looks slightly bent at the edge.
- When only a short stretch of two displays faces each other, the dots don't appear. If one is farther away, a little mismatch remains toward the ends.
- It relies on the size each display reports. If a size can't be read, the app asks for the inches before showing the lines. If it is wrong, double-click the display in the diagram to correct it.
- Only pointer correction is remembered per desk. The app can't yet switch the display arrangement itself between desks, such as home and work.
- It doesn't work while mirroring, or with only one display.
- Two displays that don't touch in the macOS arrangement can't be lined up with each other, even if they are side by side on your desk. If two diagonal displays touch only at a corner, a dashed blue outline in the diagram shows where to move one so the pointer can get across. With three or more displays that are already connected elsewhere, a spot where two of them barely touch at a corner is left out.

## Build it yourself

An app you built yourself opens without being stopped. You need the Command Line Tools (`xcode-select --install`). Xcode is not required.

```sh
git clone https://github.com/ASRISE/monitormatch.git
cd monitormatch
./scripts/build.sh
open dist/MonitorMatch.app
```

## Development

```sh
swift build
swift test
./scripts/snapshots.sh              # writes a picture of every screen to .build/snapshots
./scripts/docs-images.sh            # redraws the pictures in the README and on the web page
./scripts/site.sh                   # puts the web page together in dist/site
./scripts/test-install.sh           # tries install.sh with a made-up app in a temporary folder
./scripts/release.sh                # makes the zip to hand out, and its SHA-256, in dist
```

`swift test` works with the Command Line Tools alone. The tests use Swift Testing, and `Package.swift` passes the location of its macros.

The built executable in `.build/` or `dist/` takes these arguments:

| Argument | What it does |
|---|---|
| `--snapshot <screen> <output.png>` | Writes Japanese and English pictures without opening a window. `--snapshot list` prints the screen names. Add `--dark` at the end for the look in Dark Mode |
| `--demo` | Opens a practice session. Lining up does not change your Mac's arrangement, and the pointer is not corrected |
| `--trace [output.png]` | Runs made-up mouse movement through the correction and shows the paths as a table and a picture. With `output.gif`, draws a moving before-and-after picture. The real pointer does not move |
| `--log-report [log.csv]` | Counts how far the pointer was pulled back and how long it stopped, from the log of a test build |
| `--check` | Checks display reading, window placement, the buttons and diagram, the lines on both screens, and whether macOS reports the line windows as on screen, without showing the windows, changing the arrangement or moving the pointer. A Dock icon appears briefly. The exit status is 3 when real mouse use got in the way of a check |

### When correction misbehaves

Only a test build made with `./scripts/build.sh --record` keeps the movement from 0.5 seconds before to 0.5 seconds after each correction, in `~/Library/Logs/MonitorMatch/crossings.csv`. A normal build keeps nothing.

The log holds pointer positions within 300 points of an edge, times, where the pointer was moved to, and how many movements came from the mouse. It never holds screen contents, key presses or app names, and it is not sent anywhere. Each file is at most 1 MB, and only two are kept.

After using it, count with `dist/MonitorMatch.app/Contents/MacOS/MonitorMatch --log-report`.

- Pulled back: how far the pointer was moved against the direction it was going, compared with its real position just before. 2 points or more counts as one.
- Stopped: the time from the correction until the pointer next moved. 0.1 seconds or more counts as one. It is not counted when the hand was already still.

Positions are calculated in `Sources/MonitorMatchCore`, which touches neither the screen nor Core Graphics. Reading, writing and the interface live in `Sources/MonitorMatchApp`.

## Take part

See [CONTRIBUTING.en.md](CONTRIBUTING.en.md) for reporting problems and changing the code.

## License

[MIT](LICENSE)
