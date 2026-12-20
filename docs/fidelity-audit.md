# Presentation fidelity audit

Run these checks with Godot 4.8 and a disposable data directory. The PC PACs,
installed copy, reference captures, and reports are local inputs/outputs;
none belongs in Git.

The evidence levels are independent:

1. **Extraction:** PAC table and expected size versus installed file. Size
   agreement is not a byte-for-byte decompression check.
2. **Reference:** calls reached by evaluating the original script and cues
   produced by the importer. These are separate tallies, not proof that each
   call produced a cue or that either was reached by the player. Native UI
   behavior must be supplied as a separate reference when it is not in the
   script. The literal search reports only filename matches and explicit voice
   markers; a basename shared by several packs stays ambiguous.
3. **Execution:** opt-in events from a running port. A texture becoming ready,
   a draw submission, and audio submission are distinct. A draw call can
   still be occluded or clipped. An audio play call can still be muted.
4. **Fidelity:** compare an exercised case to independent original evidence.
   Only the properties expressed by the case are checked. Use targeted
   screenshots, pixel samples or PCM to make claims about visible or audible
   results.

```sh
export XDG_DATA_HOME=/path/to/disposable/profile
godot --headless --path aquarium-godot \
  --script res://tools/fidelity_inventory.gd -- \
  "/path/to/original/PAC/folder" \
  "$XDG_DATA_HOME/godot/app_userdata/AQUARIUM Godot/game" \
  /tmp/aquarium-inventory.json

godot --headless --path aquarium-godot \
  --script res://tests/extra_navigation.gd -- --fidelity-trace
python3 aquarium-godot/tools/fidelity_compare.py \
  aquarium-godot/tools/fidelity_bonus_reference.json \
  "$XDG_DATA_HOME/godot/app_userdata/AQUARIUM Godot/fidelity-trace.ndjson"
```

For manual traces, append `-- --fidelity-trace` to the normal launch. The file
is replaced at the start of an opted-in run and is never written by default.
The comparator requires a harness to mark completion of each reference case;
a conversation, route or UI state omitted from the trace stays **not verified**.
It never infers that an original asset is unused from a lack of events. A
reference that asserts original disuse must cite independent evidence.

The trace currently covers ordinary SPM draw submissions, story picture-cache
access, selected story and GUI drawing paths (including portrait and in-scene
video submissions), message readiness and selected audio playback. It does not yet cover all video frames, mixed audio, fonts,
mask composition, every render path, or all UI states. No global percentage
of fidelity can be inferred from it.
