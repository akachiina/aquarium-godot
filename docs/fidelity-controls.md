# Repeating the five A/B controls

Run the **same test files** against public base `ac35d9390f1bca784710db14a10a68324b1a1a03` and the local fidelity candidate. Do not cherry-pick the five product fixes into the base. Place `tests/fidelity_controls.gd`, `tests/fidelity_portrait_pixels.gd` and (for the installed touch regression) `tests/choice_contact.gd` under each checkout's `aquarium-godot/`. Use Godot 4.8, separate disposable profiles and the same legally installed PC resources. Do not share a writable graph cache or settings between the builds. Do not point a test or installer at your normal saves.

In a shell with `ROOT` set to the checkout and `XDG_DATA_HOME` set to **that checkout's disposable, installed profile**, run:

```sh
mkdir -p "$PWD/control-results" "$PWD/pixel-results"
for lang in jp en; do
  godot --headless --path "$ROOT/aquarium-godot" \
    --script res://tests/fidelity_controls.gd -- "--$lang" \
    "--report=$PWD/control-results/$lang.json"
  godot --headless --path "$ROOT/aquarium-godot" \
    --script res://tests/choice_contact.gd -- --installed "--$lang"
done
```

The first script returns 0 for a scoped match, 1 for a detected difference, 2 for incomplete evidence. Expect an intentional non-zero result on the uncorrected base. Inspect stderr for script errors as well; a missing report or missing row is not a pass. Add `--only=choice`, `--only=story` or `--only=bonus` after the argument separator for a narrowly scoped rerun. Use unique `--report` filenames and separate output directories for baseline and candidate. The reporter calls the shared comparison tool rather than implementing a second coverage classifier:

```sh
python3 "$CANDIDATE/aquarium-godot/tools/fidelity_controls_report.py" \
  "$PWD"/control-results/*.json --dir "$PWD/controls-strict"
```

- The three stage/UI contracts check authored boat layer names and alpha, the historical BACKLOG expression and row height, and dialogue face selection. A successful model or layout result **does not** prove that the face survived clipping or occlusion. The expectation sources are the original screenshots, original script, expression table and native evidence recorded with the cases.
- The touch test feeds the viewport, checks the highlighted choice during contact, and counts confirmations before and after release. The original references demonstrate the **mouse** pulse. Touch behavior is tested as a port contract, not certified as an observed native input rule.
- The BONUS probe enters the real EXTRA screen, then taps both mode tabs through the viewport. It compares the selected stream's compressed packets with the original pack's clip and compares captured SystemVoice PCM with a separate playback of that specific clip. Calibration must be audible even on the defective build; a disabled/missing capture cannot pass by returning silence. Reselect and mute are separate negative observations. This proves contribution to that bus, **not** speaker output or the exact original mix. The PCM comparison is intentionally bounded to the initial 128 ms after onset: timing, voice duration and waveform at the device speaker are not certified. PCM is discarded after measurement.
- Reports use script/beat, occurrence and asset IDs, not dialogue or PNG/audio dumps. Keep private references local.

## Additional graphical probes (desktop)

In a graphical session use a 1920×1080 game viewport with installed Japanese/English fonts; no editor, overlays or forced scaling. Run once for each locale and checkout, e.g.:

```sh
godot --resolution 1920x1080 --path "$ROOT/aquarium-godot" \
  --script res://tests/fidelity_portrait_pixels.gd -- --jp \
  "--report=$PWD/pixel-results/jp.json"
```

Store these pixel reports separately from the primary control JSON; the reporter above accepts the primary control format only. With no functioning renderer the graphical probe returns 2, not a pass. The independent face templates are sampled from the user's own installed PAC images; only diverse, opaque texels inside the final viewport are compared. The boat test re-renders a frozen production stage without one specified layer, then restores it; its positive result requires the original composite to recur and observable pixels to change for that layer. This measures contribution to that isolated stage, not fidelity of the whole CG. The choice probe follows a base-colour texel away from text and cursor while hovering and leaving. Treat initial tolerances and limited screen geometry as needing calibration against original captures; a mismatch warrants inspecting a targeted ROI, not a speculative production fix.
