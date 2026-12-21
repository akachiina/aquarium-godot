# AQUARIUM (あくありうむ。) Port for Godot

<p align="center"><b>English</b> | <a href="docs/README.ja.md">日本語</a></p>

🚧 Work in progress.

An unofficial fan port of Entergram's visual novel AQUARIUM (あくありうむ。), developed on the
NeXAS engine, recreated in Godot.

## Project goals

- Native support for more platforms.
- Visuals, sound and behaviour as faithful as possible to the original.
- Mod support in the future.
- Community translations.
- Optional quality-of-life improvements.

## Features

- Full story in English and Japanese, including the additional episode.
- Character sprites, expressions, animations, camera movements and visual effects.
- Animated and video cutscenes.
- Original menus, including CONFIG, LOAD MENU, SAVE MENU, CG MODE and MUSIC MODE.
- Save/Load, Auto Save, Quick Save, Backlog, Auto and Skip.
- Keyboard, mouse, controller and touch input. (controller and touch support are still experimental)

## Screenshots

<table>
  <tr>
    <td><img src="docs/screenshots/title.png" width="480"></td>
    <td><img src="docs/screenshots/story-1.png" width="480"></td>
  </tr>
  <tr>
    <td><img src="docs/screenshots/story-2.png" width="480"></td>
    <td><img src="docs/screenshots/config.png" width="480"></td>
  </tr>
  <tr>
    <td><img src="docs/screenshots/extra.png" width="480"></td>
    <td><img src="docs/screenshots/install.png" width="480"></td>
  </tr>
</table>

## Getting started

You need your own copy of the PC release of AQUARIUM. The port does not include the game and
cannot run without it!!

You also need about 4 GB free. That is the space the extracted files take.

1. Clone the repository and open the `aquarium-godot` folder in
   [Godot 4.8](https://godotengine.org/download/archive/4.8-stable/).
2. Run the project. The first launch opens the INSTALL MENU.
3. Choose the folder that holds your copy (the one with `Aquarium.exe` and the 14 required
   `.pac` files), then press INSTALL. The `Manual/` folder is optional.

After the install, the project runs without the original folder. The port reads the original
files but does not run `Aquarium.exe`.

## Development status

The story and additional episode are playable in English and Japanese. Testing and
improvements are still ongoing.

Development is currently focused on fidelity to the original game, missing features,
stability and performance.

The port has been tested on Linux (x86-64) and in private Android (ARM64) builds on a
physical device. Windows (x86-64) video binaries are included, but the game has not been
tested on Windows. macOS, iOS and Web are not validated.

For those interested in experimenting with macOS, iOS or other unsupported platforms and
architectures, [godot-vlc](https://github.com/xiSage/godot-vlc) will need to be built and
potentially adapted for the target platform.

## Why I started this project

I started this project because, I'll admit, I have nothing better to do with my life. But I do
have a genuine soft spot for Aqua, so here I am, recreating her game in a new engine :D

I remember during her graduation she asked us several times not to forget her. I guess this
project is my little way of doing that.

I'd also like more people to be able to play AQUARIUM, and maybe create their own stories
from it ^^

## Disclaimer & Credits

### Legal

> [!WARNING]
> This is an unofficial, non-profit fan project and is not affiliated with,
> endorsed by, or sponsored by Entergram, COVER Corporation, or hololive production.
>
> All rights to the original AQUARIUM (あくありうむ。), including its characters,
> artwork, music, voice recordings, and other copyrighted materials, belong
> to their respective rights holders.
>
> This project does not distribute the original game files and is not intended
> to replace the original commercial release. Users must provide their own
> legally obtained copy of the game.

AQUARIUM and all of its assets are © COVER Corp. and © ENTERGRAM. This is an unofficial
fan-made port, not affiliated with or endorsed by the original rights holders. You need your
own copy of the game.

The port's own source code is MIT licensed (see LICENSE). That licence does not cover the
original game, its assets, or the third-party components below.

### Third-party components

- **Godot Engine** — the engine the port is built on. MIT licensed.
  <https://godotengine.org>
- **godot-vlc** by xiSage, version 1.4.1 — plays the game's WMV videos. Included with its official
  release binaries for Linux, Windows and Android, unmodified. LGPL-2.1-or-later, with a
  LibVLC runtime under LGPLv3. <https://github.com/xiSage/godot-vlc>
- **Fonts** — Fredoka and Gen Jyuu Gothic (源柔ゴシック), used by the installer's interface,
  under the SIL Open Font License 1.1.

Versions, sources, licence texts and corresponding source links are in
[THIRD_PARTY.md](THIRD_PARTY.md).

### Installer art

The installer uses a small number of original game files so that its screens can be drawn the
way the original draws them. They are listed with their origin in
`aquarium-godot/installation/original_art/ORIGINS.md`. No other game file is included.

### Thanks

Special thanks to **[KDW](https://github.com/kdw-code)** for sharing research, tools and
knowledge about the NeXAS engine, and **[User17055](https://github.com/User17055)**, for helping me out during the development of this project.
<hr>

<p align="center"><sub>This repository was created on December 1st, Minato Aqua's
(湊あくあ) birthday.<br>
Happy birthday, Aqua! ⚓🩵🩷</sub></p>
