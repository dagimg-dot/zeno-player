# Zeno Player

A video player for Linux in Zig, in the spirit of PotPlayer: dense, quick and drawn by itself. mpv plays, nanoui draws the window, and the video sits on a surface of its own under it.

## Stack

- **Zig 0.17.0 only.** Check `zig version`, and use `~/.zvm/0.17.0/zig` when the global one differs.
- **libmpv** through its client and render APIs. `src/mpv/c.zig` declares the part we use, so no system needs mpv's headers to check the code.
- **nanoui** draws everything. `build.zig.zon` pins a commit of github.com/dagimg-dot/nanoui, branch `wayland`, until its Wayland backend is released. Never edit nanoui from here. After moving the pin, rerun the tests: `src/screen/linux/client.zig` reaches into its Wayland backend.
- **Linux first**, on Wayland. The other libraries are EGL and GBM (video buffers) and fontconfig (fonts for other scripts). libsystemd, or elogind or basu in its place, is loaded while running (`system/linux/SdBus.zig`), for the file picker, the media keys and the power. Ask before adding any other.

## Layout

Each line is a module with one public file, its `root.zig`. A module sees only what `build.zig` gives it, which is always something above it here, so an import the wrong way doesn't compile.

```
core/         zeno-core: plain data and its rules. No OS calls, no nanoui, no mpv.
  files/        names of files and links, their order, playlists on disk
  playback/     speed, loop, chapters, picture adjustments, times, the timer, swipes on a touchpad
  playlist/     the playlist, where files were left, the last session
  tracks/       audio and subtitle tracks, languages, how subtitles look
  themes/       the theme model, its files
system/       zeno-system: the machine. Settings, history, media files, the clock.
  folders/ picker/ fonts/ remote/ power/   what differs between systems, in linux/ and dummy/. remote/ is what desktops see and control (MPRIS), power/ sleeps and shuts down (windows/ and macos/ too)
src/mpv/      zeno-mpv: the only code that knows mpv. Client.zig (one mpv), Drawing.zig (its picture)
src/player/   zeno-player: the file playing, the seek previews, and the pictures in the playlist
src/screen/   zeno-screen: the window, the video under it, a second window (Dialog.zig), in linux/ and dummy/
src/ui/       zeno-ui: controls, sliders, icons, colours, motion. Knows nothing of the app.
src/app/      zeno-app: what the app does. State.zig puts the parts together.
src/views/    zeno-views: what the windows show. window.zig is the whole of the player, settings/window.zig of the settings
src/main.zig  start-up. src/Args.zig, src/Bench.zig
src/tests/    the whole app, drawn offscreen
```

Everything the settings window can set is a `Setting` (`src/app/setting.zig`): its name, its page and other words for it, once for the rows and the search. A new row takes its name from there, or the search wouldn't find it. The player's keys work in that window too, after its own controls: one that wants a key takes it with `controls.takeKey`.

`src/app` in the order of its parts, each knowing only those before it: `Notices` (messages, warnings), `Memory` (what is saved), `Look` (themes), `Activity` (when controls show and frames are drawn), `Tracks`, `Playback` (the open file), `Queue` (the playlist), `Timer` (what happens later), `Picker`, `Overlay` (what is open over the video), `SettingsWindow`, and `About` (which version this is, and its pages on the web).

## Rules

- **Layering.**
  - Imports go one way. When a lower layer has news for a higher one, it calls a `core.Callback` it was given.
  - What several layers need is written once, in the lowest that can own it: times in `core.timecode`, the clock in `system.clock`, locks and waiting in `system.Monitor`, whole-file saving in `system/replace.zig`.
  - What Zeno needs from mpv goes through `mpv.Client`, in Zeno's words. No property name leaves `src/mpv`, except in `Bench.zig` and tests.
  - Views call what `src/app` offers, and don't change its fields, other than what is open in `Overlay`.
- **Commands.** Everything with a key is a `Command` (`src/app/command.zig`): its name, key, when it is available and what it does, once for the keyboard, the menu, the buttons and their tooltips. Tests keep the README's table and the list of shortcuts complete. What the desktop asks for comes through `src/app/desktop.zig`. The lock stops all of them in `Command.held`.
- **Systems.** Code for one system lives in a `linux/` folder with a `dummy/` beside it, chosen in the folder's `root.zig`. Nothing else asks which system it is. `zig build check-cross` compiles all of it for Windows and macOS.
- **Threads.** mpv's callbacks, the video, the previews, the playlist's pictures and the fonts each have their own. Only the main thread touches the app: others wake it with `screen.onMain`. What is opened is looked through on a `system.Errand`, because a drive may take seconds to answer, or never do: nobody waits for one, and tests ask theirs of a `system.TestDrive`.
- **Frames.** mpv tells the time with every picture, but the window is drawn again only when what it shows changes (`Activity.shows`). The video never waits for the window. Only while the playlist slides does the window follow the video: `Screen.videoAt` gives where the last finished picture is, and the compositor shows both at once.
- **Out of sight.** Nothing is drawn that nobody sees, and after ten seconds a film goes on with its sound alone, if this computer makes its pictures fast enough to have them back at once (`src/app/Alone.zig` has the terms). mpv has only black to show then, so the last picture is kept with `Screen.show` before, and until the next is there.
- **Windows.** They are made with `screen.newWindow`, which gives the first frame its theme. nanoui's own `theme` option is for good: the font would never change.
- **Views.** A view is a function of the state. Items in a list have a stable `ui.key`. Text must outlive the call: format it with `c.print`. All motion goes through `ui/motion.zig`, all colour through the theme, sizes of text and round corners from `ui/scale.zig`, and the font is the one chosen in the settings: no view names one. `ui/fonts.zig` has those Zeno brings, `ui/InstalledFonts.zig` those of the computer.
- **Power.** The computer sleeps or shuts down only through `system.power`, and only `State.listen` connects it. Tests stand in for it (`src/tests/timer.zig`) or talk to a logind of their own on a private bus (`system/linux/TestBus.zig`). Never try the real one.
- **The person's files.** Tests get folders of their own. Never write to the person's settings, history or playlists while working.

## Code style

- `zig fmt`. A file that is a type is TitleCase, every other snake_case.
- No comments that restate the code. A comment says why, when the code can't: units, lifetimes, threads, and what would otherwise look wrong.
- A blank line between steps.
- An error is returned, told to the person, or logged. `catch {}` needs a reason beside it.
- Containers start `.empty` and get the allocator on each call. Pass the allocator and `std.Io` down.
- Tests are named for what a person would notice. A bug fix comes with one.

## Verification

- `zig build check` and `zig build test`, and `zig build test -Doptimize=ReleaseSafe` for anything with threads or pointers.
- A file with tests that its module's `root.zig` doesn't offer is named in a `test` block, or they may be left out.
- `-Dtest-filter="some words"` runs only the tests with those words in their name.
- A change to how something looks: `ZENO_SHOTS=folder zig build test-behaviour` writes pictures of the window. Look at them.
- A change to the video: `zeno-player --bench 8 --fullscreen FILE` prints frames shown and dropped, the longest gap and the CPU used. Compare with the build before.
- Never send keys or clicks to a Zeno the person is using.

## Docs

`README.md` for people, `THEMES.md` for theme authors, this file for whoever changes the code. Plain words, no em dashes, no emoji. `CLAUDE.md` is a link to this file.

## Commits

Only when asked, one thing each, with a semantic prefix (`feat:`, `fix:`, `refactor:`, `docs:`, `build:`, `chore:`) in the present tense. No attribution lines.

## Reports

What changed, how it was checked, and what was left out and why. Lead with what couldn't be checked.
