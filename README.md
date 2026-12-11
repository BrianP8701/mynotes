# MyNotes

A small notes pane for macOS that floats above everything, including full-screen apps, and melts into a drop of liquid glass when you don't need it.

![MyNotes floating over a full-screen app](demo/demo.gif)

[Full-quality video](demo/demo.mp4)

## What it does

- **Always there.** Stays on top on every Space and over full-screen apps, without stealing focus from what you're working in.
- **Out of the way.** Collapses into a living blob of liquid glass (⌘M, the ↘↖ button, or double-click the top bar). Click the blob and it pours back out into the pane. The top-right corner stays put both ways.
- **Feels like liquid.** Drag the blob and it stretches, trails and wobbles back into shape.
- **Folders and notes.** A sidebar file tree. Notes are plain `.md` files in `~/Library/Application Support/MyNotes/Notes`, so they're yours.
- **Quiet.** Lives in the menu bar, no Dock icon. Optional open at login.

## Install

Needs macOS 14 or later and the Xcode command line tools (`xcode-select --install`). Liquid Glass needs macOS 26; older versions fall back to a blur.

```sh
git clone https://github.com/BrianP8701/mynotes.git
cd mynotes
./build.sh
open ~/Applications/MyNotes.app
```

## Shortcuts

| | |
|---|---|
| ⌘N | New note |
| ⇧⌘N | New folder |
| ⌃⌘S | Toggle sidebar |
| ⌘M | Collapse to the blob |
| ⌘+ / ⌘- / ⌘0 | Zoom text in / out / actual size |
| Return | Rename the selected note or folder |
| Delete | Move it to the Trash |

## How the liquid works

The blob and the pane are both drawn as the same ring of 384 points, joined with a centripetal Catmull-Rom spline and used as a mask over a system glass view. Expanding and collapsing move every point on its own spring, staggered by its distance from the anchored corner, so the glass pours out and gets pulled back in rather than scaling. The resting blob is a sum of slow waves at unrelated periods, so its motion never visibly repeats. Dragging runs a small soft body: point masses held to the cursor near where you grabbed, surface tension between neighbours, and area kept constant, filtered to a few smooth harmonics so the drop stays round. The window never resizes during the animation, and clicks outside the visible shape pass through to the app underneath.

All of it is about 1,400 lines of Swift and AppKit, with no dependencies.

## License

MIT
