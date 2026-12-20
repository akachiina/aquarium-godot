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

## Occurrence audit

Use Godot 4.8 and a fresh **disposable** profile. Never point these tests at
your normal profile: the UI tests can change settings, progress, and saves.
Run the editor once to import the project and load the bundled VLC extension
(`godot --headless --path aquarium-godot --editor --import` also works for
this setup step). Install your own original with the normal installer.
Use the same original PAC revision on both sides of an A/B comparison.

Set `AQUARIUM_AUDIT_PROVENANCE=1` for the audit processes only. The
importer uses a different graph filename for provenance-tagged graphs; ordinary
sessions keep using their existing graph format and names. Recorded provenance
uses the source script's logical name and decoded instruction index. A site
inside a macro is `scene#fnN@PC`; multiple invocations retain that source site
and can be distinguished by route, stage, and event sequence. This is not a
binary address in the executable or a change to the save format.

```sh
export XDG_DATA_HOME=/path/to/disposable/profile
export AQUARIUM_AUDIT_PROVENANCE=1
GAME="$XDG_DATA_HOME/godot/app_userdata/AQUARIUM Godot/game"
OUT=/path/to/private/output   # create it first; do not add it to Git
godot --headless --path aquarium-godot --script res://tools/fidelity_inventory.gd -- \
  /path/to/licensed/original "$GAME" "$OUT/inventory.json" "$OUT/occurrences.ndjson"
godot --headless --path aquarium-godot --script res://tests/story_routes.gd -- \
  --audit-output="$OUT/routes.ndjson"
python3 aquarium-godot/tools/fidelity_join.py "$OUT/inventory.json" "$OUT/occurrences.ndjson" \
  --trace "$OUT/routes.ndjson" --occurrences "$OUT/occurrence-matrix.jsonl.gz" \
  --assets "$OUT/asset-matrix.jsonl.gz" --summary "$OUT/coverage.json"
```

The raw occurrence scan reads the physical PAC members independently from
graph generation. Optional evaluator output and tagged imported cues are the
other side of the comparison. Ambiguous basenames, computed operands,
unreachable function bodies and unknown table layouts are not proof of a
missing resource. In the compact inventory report some libraries cannot be
evaluated as standalone scenes: review the errors, even when the raw source
scan and the story routes finish. A model trace is evidence of reaching a
cue, not rendering or audio. For additional positive dispatch evidence, run
the game or a UI harness with `-- --fidelity-trace` and pass a **copy** of that
NDJSON using another `--trace`. Live cue dispatch and draw/voice submissions
are distinct from asset-specific output observations. Ordinary gameplay
traces are limited; the route harness has a larger bound and exits nonzero
on truncation. Incomplete branch prefixes are not completed routes.

### Control runs and observations

Use the same copy of `tests/fidelity_controls.gd` on the clean baseline
`ac35d9390f1bca784710db14a10a68324b1a1a03` and the patched tree. Keep
separate test profiles and compiled caches. Run `--jp` and `--en` with
`--report=/path/to/private/output/control.json`; choose a different output
file per run. Exit 1 on the baseline is expected where a control detects its
target. Exit 2 means missing/unverified evidence and is not an expected
failure. The checks distinguish logical composition, history and input state
from pixels; the BONUS audio check also compares an isolated bus signal with
the corresponding original clip. This is not a test of physical speakers.

A graphically rendered run of the focused portrait tests needs a real display
backend, not the dummy headless viewport. The offline
`tools/fidelity_pixels.py --help` gives the alignment and tolerance contract
for comparing the same region in an asset-specific positive capture, a
negative control and the observed frame. Use lossless captures at the same
geometry, avoid the cursor/text as discriminating features, and check that
the only purposeful change in the reference pair is the feature being tested.
A regional match is not a whole-frame or motion-timing match.

For the original Wine pilot, use an isolated prefix with the licensed
installation and copy only the test saves required by the scenario. Record
the original executable/PAC revision, Wine version, UI and story language,
window geometry, timing settings, audio device and input sequence. Use a
visible X11 session (or an independently working virtual display) and a
dedicated PipeWire/Pulse monitor or equivalent per-application audio output.
Preflight with TITLE and a known audible tab switch. Capture the window and
that isolated audio from the same clock, mark actions in order, and repeat.
Verify a window grab really contains game pixels and the monitor is neither
silent nor contaminated. For a timing claim compare an uninterrupted
sequence, starting before the first cue, not two stills. If Wine video/audio
is not working, record the blocked observer and use existing captures or raw
source at their proper evidence level. Do not substitute PAC accesses for
audio or video output. Use asset-specific IDs instead of dialogue in shared
reports.
