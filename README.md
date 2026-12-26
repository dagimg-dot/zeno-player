<div align="center">

<img src="src/ui/assets/app/zeno-player.svg" width="88" height="88" alt="">

<h1>Zeno Player</h1>

<p><strong>A fast video player for Linux, in the spirit of PotPlayer.</strong><br>
mpv plays the files. The window is drawn natively in Zig, over the video.</p>

<p>
<img alt="Zig 0.17" src="https://img.shields.io/badge/zig-0.17-FFD60A?style=flat-square&logo=zig&logoColor=black">
<img alt="Linux" src="https://img.shields.io/badge/platform-linux-FFD60A?style=flat-square&logo=linux&logoColor=black">
<a href="LICENSE"><img alt="MIT license" src="https://img.shields.io/badge/license-MIT-555?style=flat-square"></a>
</p>

<p>
<a href="#features">Features</a> ·
<a href="#install">Install</a> ·
<a href="#keyboard">Keyboard</a> ·
<a href="#development">Development</a> ·
<a href="#credits">Credits</a>
</p>

<img src="screenshots/dark.webp" alt="Zeno in Graphite Dark: a sunset over a mountain lake with a subtitle, and the controls over it. The pointer is on the seek bar, and a small picture above it shows the same lake at night, with the chapter's name, Stars, and the time" width="800">
<br><sub>Graphite Dark. Hovering over the seek bar shows the picture at that moment and the chapter it is in.</sub>
<br><br>
<img src="screenshots/light.webp" alt="Zeno in Graphite Light: the lake by day with a subtitle, and beside the video the playlist, with a picture and the name of each of the nine files in the folder" width="800">
<br><sub>Graphite Light. Opening one video brings the rest of its folder into the playlist, with a picture of each.</sub>

</div>

## Features

| | |
|---|---|
| **Playlist** | Drop files and folders on the window and they play in order, with episode 2 before episode 10. Open one video and the rest of its folder comes along. The playlist sits in a panel on the right, with a picture of each video, and can be saved. |
| **Links** | Copy a link to a video and press `Ctrl V`, or drag it in from the browser. Videos on pages like YouTube's play too, with [yt-dlp](https://github.com/yt-dlp/yt-dlp) installed and up to date. |
| **Seek preview** | Hover over the seek bar to see the picture at that moment, and the name of the chapter it is in. |
| **Resume** | A video goes on from where you left it, and the last playlist is offered again when Zeno opens. |
| **Subtitles** | Pick from those in the file and beside it, drop in another, and see each at once. Size, position, colour, font, edge and timing can be changed. A sample on the video shows the look while nobody speaks. The language you pick is used in the next video too. |
| **Audio** | Switch between the tracks of a file. The language you pick is kept, as with subtitles. |
| **Playback** | Speed from 0.2x to 4x at the same pitch, one frame at a time in both directions, a stretch that repeats, chapters, and saving the picture on screen. |
| **Picture** | Shape, rotation, zoom, brightness, contrast and saturation. |
| **Timer** | After a while, at the end of the file or of the playlist, Zeno pauses, closes, or puts the computer to sleep or shuts it down. The last minute fades the sound and can be put off or cancelled. |
| **Themes** | 34 built in: Graphite Dark and Light, and 32 ported from vicinae. One for dark and one for light, following the desktop or fixed. Add your own (see [THEMES.md](THEMES.md)). |
| **Font** | Any font on your computer that has English letters, for Zeno's own windows. Find it by typing its name. Lexend and Hanken Grotesk come with it. |

## Install

There are no ready-made packages yet, so build Zeno with Zig 0.17.0. It needs a Wayland desktop, and these libraries with their development files: mpv 0.39 or newer, EGL, GBM and fontconfig. The file picker, the media keys and the timer's sleep and shut down use libsystemd, elogind or basu when one is there.

| | |
|---|---|
| Arch | `sudo pacman -S mpv mesa fontconfig` |
| Fedora | `sudo dnf install mpv-devel mesa-libEGL-devel mesa-libgbm-devel fontconfig-devel` |
| Debian, Ubuntu | `sudo apt install libmpv-dev libegl-dev libgbm-dev libfontconfig-dev` |

```sh
git clone https://github.com/dagimg-dot/zeno-player
cd zeno-player
zig build install -Doptimize=ReleaseSafe --prefix ~/.local
```

That puts `zeno-player` in `~/.local/bin`, and its desktop entry and icon where your launcher and file manager find them. To try it without installing, run `zig build run -- video.mkv`. Which version is installed is on the About page of the settings, and what `zeno-player --version` prints.

Settings are saved in `~/.config/zeno-player/settings.toml`, positions and the last playlist in `~/.local/state/zeno-player`, and pictures in your Pictures folder, under Zeno. If there is a mistake in `settings.toml`, Zeno says in which line, and keeps your file as `settings.toml.old` before it writes a new one.

### The timer

The timer counts for this one time: Zeno never opens with one running. It is stopped when the computer slept in the meantime.

To sleep or shut down, Zeno asks the system: logind on Linux. It never forces its way past an app that keeps the computer awake, and says which one it is. To do something else instead, write a command for either under Timer in the settings, or in `settings.toml`:

```toml
[timer]
sleep_command = "systemctl hibernate"
shut_down_command = "~/bin/good-night.sh"
```

It runs in `/bin/sh`, with your rights. When it ends with an error, Zeno says so.

### Other systems

| | |
|---|---|
| **Linux** | Tested on an Apple Silicon Mac with niri. The compositor has to take video buffers from the graphics card (`linux-dmabuf`) and crop surfaces (`viewporter`), as most do. Where it can't, Zeno says so and plays the sound. With several graphics cards it draws with the desktop's own; `ZENO_RENDER_NODE=/dev/dri/renderD129` picks another. |
| **Windows, macOS** | Zeno doesn't run there yet. All of its code compiles for both, and what is missing has a place of its own: the video output, the file picker, and where settings go. The timer's sleep and shut down are written for both, but were never run there. |

## Keyboard

| Key | Does |
|---|---|
| `Space` | Play or pause |
| `Left`, `Right` | Back or forward 5 seconds |
| `0` to `9` | The start, 10%, 20% and so on to 90% |
| `Home`, `End` | Back to the start, or to the last seconds |
| `Up`, `Down` | Louder or quieter |
| `M` | Mute |
| `N`, `P` | Next or previous file |
| `Shift N`, `Shift P` | Next or previous chapter |
| `X` or `<`, `C` or `>`, `Z` | Slower, faster, normal speed |
| `D`, `E` | Previous or next frame |
| `[`, `]`, `\` | Repeat from here, up to here, stop repeating |
| `S`, `A` | Next subtitles, next audio track |
| `,`, `.`, `/` | Show subtitles sooner, later, on time |
| `K` | Save the picture on screen |
| `F` | Full screen |
| `Shift L` | Lock or unlock the controls: while locked, no other key or click does anything. The pointer brings up a button at the bottom that unlocks them too |
| `L` | Playlist |
| `Ctrl ,` | Settings, in a window of their own. Drag any empty part of it to move it |
| `Ctrl F` | In the settings: search them all, themes and shortcuts too. `Up`, `Down` and `Enter` open what was found |
| `Alt Left`, `Alt Right` | In the settings: back to the last page, and forward again |
| `U`, `I`, `B`, `T`, `?` | Straight to the subtitle settings, the picture, the timer, the appearance (themes and font), or this list |
| `O` | Open files |
| `Ctrl V` | Play the link you copied |
| `Q` | Quit |
| `Delete` | Take the file `Tab` is on out of the playlist |
| `Tab` | Move between controls. The arrows then move the slider it is on |
| `Escape` | Close the menu, the playlist or the settings, or leave full screen |
| Media keys | Play, pause, stop, next and previous file, from the desktop too (MPRIS) |

A click on the video plays or pauses, a double click goes full screen, the wheel changes the volume, and a right click opens the menu.

On a touchpad, slide two fingers up or down over the video for the volume, and sideways to go back or forward: slowly to find a moment, fast to cross the film. With the pointer on the seek bar or the volume, both ways move that one.

Zeno follows MPRIS, the standard for media controls on Linux. The player in your desktop's panel, headphones and tools like `playerctl -p zeno` show what plays, and can pause, skip, seek, set the volume and the speed, and open files.

## Development

```sh
zig build check       # formatting, a full build, and a compile for Windows and macOS
zig build test        # every test; zig build test-core and so on for one layer
```

The views are tested and rendered offscreen with a real mpv that plays into nothing, so no window opens while you work. [AGENTS.md](AGENTS.md) has the layout of the code and the project's rules.

A file named with a capital, like `Playlist.zig`, is one type, and the whole file is that type. A file in small letters, like `natural.zig`, is a group of functions or types.

## Credits

Inspired by [PotPlayer](https://potplayer.tv). Played by [mpv](https://mpv.io) (GPL-2.0-or-later, or LGPL-2.1-or-later, depending on how it was built), drawn with [nanoui](https://github.com/justrach/nanoui) (MIT) in [Lexend](https://github.com/googlefonts/lexend) or [Hanken Grotesk](https://github.com/marcologous/hanken-grotesk) (both SIL Open Font License, in `src/ui/assets/fonts`). The ported themes come from [vicinae](https://github.com/vicinaehq/vicinae) (GPL-3.0), with palettes by their authors; [THEMES.md](THEMES.md) lists them.

## License

[MIT](LICENSE), for Zeno's own code. The binary also carries nanoui (MIT) and the fonts Lexend and Hanken Grotesk (both SIL Open Font License 1.1). The 32 themes ported from vicinae, in `core/themes/files/`, keep vicinae's licence, GPL-3.0.
