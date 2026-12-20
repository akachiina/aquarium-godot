# Third-party components

This project uses the components below. The project's own source code is MIT licensed (see
`LICENSE`), and the original game is © COVER Corp. and © ENTERGRAM — it is not distributed
here, and nothing in this repository replaces it.

Order: the engine, the media addon and the LibVLC runtime it bundles, the fonts, and the
original game files that the installer keeps.

## Godot Engine

- Version: 4.8
- Licence: MIT
- Copyright © 2014-2026 Godot Engine contributors; © 2007-2014 Juan Linietsky, Ariel Manzur.
- Source: <https://github.com/godotengine/godot>
- Site: <https://godotengine.org>

## godot-vlc

- Version: 1.4.1 (release tag `v1.4.1`, tag commit `0e9fdbfbe5f56c67ae8ed2a7194a126b0c012569`)
- Author: xiSage
- Source: <https://github.com/xiSage/godot-vlc>
- Licence: LGPL-2.1-or-later
- Licence text: `aquarium-godot/addons/godot-vlc/LICENSE`
- Included here: `aquarium-godot/addons/godot-vlc/`, with the official release binaries for
  Linux x86-64, Windows x86-64 and Android ARM64.
- Release archive: `godot-vlc_v1.4.1.zip`, SHA-256
  `0fe8c91b0133e7d2cb00b26a6f65c9417b01b826608d0457ef84ec7d84910fc1`. That archive is the
  file the upstream's own CI produced for the tag (workflow run `45565613426`, artifact
  `godot-vlc-addon`).
- Per-file checksums: `aquarium-godot/tools/godot-vlc-bin.sha256`, 985 files. To check a
  clone:

  ```sh
  cd aquarium-godot/addons/godot-vlc
  sha256sum -c ../../tools/godot-vlc-bin.sha256
  ```

**The official binaries were not modified.** Three files in this directory differ from the
upstream release, and each is a local adaptation rather than a patched binary:

- `bin/.gdignore` — an empty file, absent upstream, that keeps Godot from importing the
  binaries as assets. It is listed in the checksum manifest like every other file.
- `godot_vlc.gdextension` — upstream ships `reloadable = true`; this copy has
  `reloadable = false`. The platform entries are the upstream ones.
- `godot_vlc.gdextension.uid` — the Godot-generated resource id, which differs between
  checkouts.

One upstream file is deliberately not included: `bin/linux-x64/vlc/plugins/plugins.dat`,
VLC's plugin cache. It is built from the plugins' modification times, so any fresh checkout
reports it as stale and rewrites it. Left out, VLC scans the plugin directories itself and
starts clean, which is how this project has always run.

The extension is LGPL-2.1-or-later. Because it ships as a separate shared library, you may
replace it with your own build of it.

## LibVLC runtime (inside the godot-vlc binaries)

The godot-vlc binaries carry a complete LibVLC runtime. We redistribute it exactly as the
upstream release ships it; we did not build or modify it.

- Licence: **LGPLv3**, which is the licence the upstream project states for its bundled
  runtime (its own wording: "Lesser GPL version 3, with advertisement clauses"). The VLC core
  is LGPL-2.1-or-later, and that "or later" is what permits distributing it under LGPLv3. The
  upstream chose the version-3 tier because it is the only way to build TLS support, whose
  crypto backend (nettle, then gmp) cannot be used under LGPL-2.1.
- Copyright: © 1996-2026 the VideoLAN team. The full list of contributors that upstream
  ships with the runtime's build tree is in `include/vlc/plugins/vlc_about.h` of the upstream
  `build/vlc` output.
- Built from: `vlc.git` at commit `546e18e53e7edf82c8b7984c62d553c995c3e183`, and, for
  Android, `libvlcjni.git` at `a8d53a9151d7e4a9a5dfd0a5eb1cd92669afdc21`. Plugin ABI 4.0.6.
  These values come from the upstream `build/vlc/vlc.lock` and from the `build-info.txt` of
  the CI run above, and they are the same on all three platforms.
- Corresponding source: <https://code.videolan.org/videolan/vlc> and
  <https://code.videolan.org/videolan/libvlcjni>. The upstream's own build scripts, pins and
  container definitions are public at
  <https://github.com/xiSage/godot-vlc/tree/v1.4.1/build/vlc>.

**Licence texts.** LGPLv3 incorporates the GNU GPL version 3 by reference, so both are
included:

- `licenses/LGPL-3.0.txt`
- `licenses/GPL-3.0.txt`

**Replacing the library.** The runtime ships as separate shared libraries (`libvlc.so.12`,
`libvlccore.so.9` and their Windows and Android counterparts) and the addon loads them at
run time, which is the shared-library mechanism the LGPL asks for. You can replace the whole
`aquarium-godot/addons/godot-vlc/` directory with your own build of the addon, or replace the
runtime libraries alone with a compatible build, without touching this project's own code.

### Libraries inside the runtime

LibVLC links further libraries. The upstream project documents the notable ones and reports
its build as GPL-free (`--disable-gpl`, so no x264, x265, DVD access or aribb24). The
packages it names:

| Package | Licence, as documented upstream |
|---|---|
| GnuTLS, with nettle and gmp | LGPLv3-or-later / GPLv2-or-later |
| live555 | LGPLv3-or-later |
| srt | MPL-2.0 |
| asdcplib (the DCP module) | BSD-style; the VLC module it enables is LGPL-2.1-or-later |
| libdsm | LGPL-2.1-or-later |
| libtasn1 4.19.0, libiconv 1.18 | LGPL-2.1 |
| freetype | FreeType Licence (BSD-style) or GPLv2, at the user's choice; VLC's build takes it under the GPL clause, which is what `--enable-ad-clauses` admits |

The plugin set also carries FFmpeg (`libavcodec`, `libavformat`), libaom, libvpx, dav1d and
libass, among others.

**What we could not verify.** The release archive contains no notice files for these
libraries — no `NOTICE`, `COPYING` or equivalent — and no complete list of them with versions.
The table above is what the upstream documents, not the result of auditing the binaries. A
complete, versioned list with each library's own notice would have to come from the upstream
project; we did not reconstruct it, and we are not claiming to have done so.

## Fonts

Fredoka and Gen Jyuu Gothic (源柔ゴシック), used by the installer's interface, and M PLUS Rounded 1c,
Rubik, Overpass and Sofia Sans Semi Condensed, used (as subsets and renamed Modified Versions,
`installation/fonts/roles/`) for live labels on the interface's original plates, and Fira Sans Condensed SemiBold
for the MODS package names, all under the SIL Open Font License 1.1. Copyright holders, sources and the full licence text are in
`aquarium-godot/installation/fonts/LICENSES.md`.

## The original game

The installer uses a small number of original game files so that its screens can be drawn the
way the original draws them. They are listed, one by one with their origin and purpose, in
`aquarium-godot/installation/original_art/ORIGINS.md`. No other file from the game is
included, and the game itself is not distributed: you need your own copy. The MOD MENU's tab
plates are not files of the project: `presentation/ui_bases.gd` makes them on the player's device
from the installed game, following the recipes in `presentation/ui_bases.json`.
