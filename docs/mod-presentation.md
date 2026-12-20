# Authored presentation

Campaign lines and variant insertions can use the original Godot stage timeline
without manipulating stage state directly.

- `presentation`: cues before the line is shown (also supported on other graph nodes).
- `after_presentation`: line-only cues dispatched with the line's text and voice.
  This means after the pre-line cue phase, **not** after the player dismisses the
  line. For a cue that should wait for the player to advance, put it in the next
  node's `presentation`.

Both phases use the same typed cue vocabulary. The following example places an
original sprite before a line, then moves it horizontally and changes its scale.

```gdscript
{
    "id": 10, "type": "line", "text": "A synthetic line.", "next": 1,
    "presentation": [
        {"type": "sprite", "asset": "original:sprite/AQUA_0101EG", "place": 107},
    ],
    "after_presentation": [
        {"type": "move_sprite", "place": 107, "x": 120, "frames": 12},
        {"type": "scale_sprite", "place": 107, "x": 125, "y": 125, "frames": 12},
        {"type": "wait_sprite", "place": 107},
    ],
}
```

- Move uses offsets in native stage pixels relative to the selected standing
  place. Omit either axis, or pass `null`, to keep it. Supply at least one.
- Scale takes both positive integer percentages (1–400), relative to the
  sprite's original size. Move and scale default to immediate; optional
  `frames` (0–600 at 60 Hz), `wait` and `queued` apply the native timeline.
  Queuing affects the same property: a move and a scale can run together.
- `wait_sprite` waits for motion at a valid place or all places when omitted.
  `finish: true` settles matching motion immediately instead of waiting.
- Moving an empty place has no effect. Place indices follow the installed
  catalogue. Reference art by its logical ID; don't redistribute original files.

Save replay reconstructs the settled state of both cue phases. Changing cues,
including post-line cues, changes the campaign replay revision.

## Native narrative video (experimental)

```gdscript
{
    "type": "native_movie", "layer": 3,
    "clip": "cutscenes/intro.ogv", "poster": "cutscenes/intro-end.png",
    "frames": 360, "wait": true,
    "x": 0, "y": 0, "width": 1920, "height": 1080, "volume": 100,
}
```

Both paths are relative to the current mod's mounted content directory and
must be exported in its PCK. The clip is an Ogg Theora video; the poster is a
Godot texture, typically the intended final still. Do not add a VLC dependency
or convert the original game's videos to use this cue.

Supply the duration explicitly in 60 Hz stage ticks (1–36,000, up to ten minutes).
It controls the layer and optional narrative wait, not playback speed. Use the
clip's intended length. With `wait: true`, skipping the wait settles the layer
immediately; remove the layer afterward if the final still should not persist.
The video texture uses ordinary story transforms. Audio, when present in the
OGV, plays through the native player at the specified volume (0–100).

Godot's current Theora backend does not support seeking here. If a video layer
is first drawn late, settled by Skip, or reconstructed from a save or BACKLOG,
the engine displays the authored poster without starting a decoder or playing
its audio. The poster also covers startup until the first video frame. It is a
deterministic fallback, not a mid-clip resume or extracted last frame.

To check a clip from your own package, play it once, skip its wait, then
reopen a save that passes the clip. Expect audio only during active playback
and the authored poster for a restored or skipped layer.

See the [Godot 4.8 VideoStreamPlayer reference](https://docs.godotengine.org/en/4.8/classes/class_videostreamplayer.html) for native codec behavior.

## Imported pictures and audio (API 0.5)

The public capabilities are `story.native_texture` and `story.native_audio`.
These examples use only owner-relative paths exported in the mod PCK. They
also work in graph insertions. No named resource from the original installation
is needed to supply the illustration, voice, effect or music here.

```gdscript
{
    "id": 0, "type": "line", "text": "Test.", "next": 1,
    "voice_clip": "audio/line.ogg",
    "presentation": [
        {"type": "native_texture", "layer": 2, "texture": "art/pier.png",
         "x": 0, "y": 0, "behind_sprites": true},
        {"type": "native_music", "clip": "audio/harbor.ogg", "volume": 70},
    ],
    "after_presentation": [
        {"type": "native_effect", "clip": "audio/bell.wav", "volume": 65},
        {"type": "move_layer", "layer": 2, "x": 20, "y": 0, "frames": 15, "wait": true},
    ],
}
```

`native_texture` places an imported Texture2D at its native size, top-left in
1920×1080 stage coordinates. The default is in front of standing sprites;
`behind_sprites` puts it with picture layers, above the background. Layer IDs
(0–255) share the existing stage slots. Reusing an ID replaces its contents;
`remove_illustration` clears it. `move_layer` takes both target coordinates,
`scale_layer` takes both axis percentages (1–400), `rotate_layer` takes
`degrees` (−3600 to 3600) and `fade_layer` takes opacity `percent` (0–100).
All four support duration in `frames`, `wait`, and same-property `queued`
animation. Use on picture layers that support the chosen transform. For
example, rotate an imported picture rather than a stock background.

`voice_clip` is the line's voice, not a sound effect: it uses CharacterVoice,
the usual voice speed, advancement and replay. It is also accepted on a short
variant line. Instead of a packaged clip, `voice_clip` can reference an existing
`original:voice/<filename.ogg|filename.wav>` ID from `api.audio_ids()`;
no original audio is copied into the package. `native_effect` uses the Effects bus, optional volume (0–100),
and optional `wait` for the finite duration. `native_music` uses the Music bus,
loops at the imported resource's loop point and stops via `stop_music`. Its
identity and volume survive save replay; playback is restarted when restoring
rather than seeking to an exact soundtrack position. Mod BGM does not create
an entry in the original Music Box. Choose an Ogg Vorbis, WAV or MP3 audio
resource and enable looping **only** for music. Voice and effects must have
finite, positive duration and must not loop. Host settings still apply.


### Original rules and emotion marks (API 0.5)

`api.rule_ids()` lists installed rule masks, such as
`original:system/rule01.fil`. A `rule_crossfade` cue uses `asset`,
`frames`, `wait` and optional booleans `invert`, `flip_x` and `flip_y`.
The stage uses the user's own mask.

`api.emotion_ids()` lists installed animation sequences by file and
sequence, e.g. `original:emotion/feelicon_音符.spm#0` if available.
An `emotion` cue accepts `asset`, `layer`, optional `x`, `y` and
`screen`. The visible SPM layer advances at its original timing until
removed; regular layer cues move, scale, fade or remove it. Missing
sequences and masks fail compilation. These are curated contracts,
not arbitrary native SPM or emitter controls.

### Installed animations and movies (API 0.7)

Capability: `story.installed_presentation`.

Use `api.animation_ids("prefix")` to list first-group, single-layer SPM
sequences in the local System assets. The literal filename prefix is optional;
filter discovery in a large installation, and don't scan from a frame callback.
A sequence must resolve its atlas sheets and page indices. This is the native
story-object renderer, not an interpreter for arbitrary multilayer UI SPMs.

```gdscript
{"type":"animation", "asset":sequence_id, "layer":6, "x":700, "y":320}
{"type":"animation", "asset":sequence_id, "layer":7, "cell":1, "screen":true}
{"type":"flash", "percent":80, "frames":6, "wait":true}
{"type":"flash", "percent":0, "frames":12}
```

A sequence ID has the form `original:animation/<file.spm>#<sequence>`.
Omit `cell` to animate using authored timing, or choose a zero-based cell.
Layer transforms, removal, and restoration follow existing stage semantics;
`screen` opts out of camera-world placement. Flash targets the native white
cover (0–100); fade targets the black cover.

`api.movie_ids()` lists `original:movie/<filename>` IDs with usable local
headers and a supported backend. Play these through `original_movie`, e.g.:

```gdscript
{"type":"original_movie", "asset":movie_id, "layer":10, "wait":true}
```

The installed file supplies duration, dimensions and render scale. Layer
objects use the native movie position (`x`, `y`, default zero); embedded
video is silent. For an installed WMV/MP4 cutscene use `fullscreen:true`
to add the stock black backing and enable its audio (`volume` 0–100).
VLC handles installed video only when available; NMV animations use the
original frame reader without VLC. This does not replace `native_movie` for
mod-supplied Theora. For imported-frame precision at restore, the native
backend's limits still apply; catalog discovery is not proof of decode or
presentation on a specific device.
