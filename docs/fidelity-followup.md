# MUSIC MODE: shuffle transport regression

On the original, the shuffle branches in the Previous and Next handlers
(`006c0cd0` and `006c0e40`) rebuild the list when crossing its first or last
position. The builder (`006c4ab0`) does not pin or exclude the track that
finished. Previous uses the last entry of the new list, Next uses the first,
and automatic advance uses the same Next handler. This change only affects
those boundaries; it does not replace the RNG, reproduce the original RNG's
seed sequence, or redesign selection when entering shuffle.

Run the deterministic Godot 4.8 regression with a disposable user profile
and synthetic recordings (no original installation required):

```sh
tmp="$(mktemp -d)"
mkdir "$tmp/tracks"
for i in 0 1 2 3; do
  ffmpeg -v error -f lavfi -i "sine=frequency=$((330+110*i)):sample_rate=44100" \
    -t 1 -c:a libvorbis "$tmp/tracks/$i.ogg"
done
XDG_DATA_HOME="$tmp/data" XDG_CACHE_HOME="$tmp/cache" \
  godot --headless --audio-driver Dummy --path aquarium-godot \
    --script res://tests/extra_shuffle.gd -- "$tmp/tracks"
```

The test uses the actual player and four OGG files, with one track locked.
It checks fresh permutations in both directions across controlled seeds,
within-cycle navigation, auto-advance, pause, repeat modes, and zero or one
unlocked tracks. It measures selection and playback state, not device audio.
