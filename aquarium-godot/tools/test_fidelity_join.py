import json
import tempfile
import unittest
from pathlib import Path

from fidelity_join import join, stream


def write(path, rows):
    path.write_text("".join(json.dumps(row) + "\n" for row in rows), encoding="utf-8")


class SiteJoinTests(unittest.TestCase):
    def test_same_pc_and_filename_does_not_merge_locales_roles_or_stage(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            source, trace, out, assets = [root / n for n in ("source", "trace", "out.jsonl.gz", "assets")]
            inventory = {"scripts": {k + "/s": {"file": f} for k, f in [
                ("jp", "s.bin"), ("en", "s_en.bin")]}, "packs": {"voice": {"v.ogg": {}}}}
            raw = {"kind": "raw_native_call", "context": "script/s.bin", "occurrence": "s@1", "id": "0x098"}
            cue = {"kind": "imported_cue", "context": "jp/s", "id": "background",
                   "origin": {"occurrence": "s@1", "native": 152}}
            voice = {"kind": "raw_voice_tag", "context": "script/s.bin",
                     "id": "@v01", "occurrence": "s@2", "beat": "s:0001", "assets": ["voice/v.ogg"]}
            write(source, [raw, dict(raw, context="script/s_en.bin"), cue,
                           dict(raw, id="0x075", occurrence="s@7"),
                           dict(raw, kind="raw_function_call", id="0x8001"),
                           dict(raw, occurrence="s#fn77@9", id="0x238"),
                           voice, {"kind":"imported_voice", "context":"jp/s", "beat":"s:0001", "id":"v",
                                   "assets":["voice/v.ogg"]}])
            write(trace, [{"kind": "model_reached", "context": "jp/route/s/[]", "id": "background",
                           "occurrence": "s@1", "detail":{"native":152}},
                          {"kind":"model_step","context":"jp/route/s/[]","id":"s:0001"},
                          {"kind":"context_complete","context":"jp/route/s/[]",
                           "detail":{"observers":["model_reached"]}}])
            report = join(inventory, source, [trace], out, assets)
            rows = list(stream(out))
            self.assertEqual(rows[0]["coverage"], "route_model_reached")
            self.assertNotIn("dispatches_by_cue", rows[0])
            self.assertEqual(rows[1]["coverage"], "non_cue_or_unresolved")
            self.assertEqual(rows[2]["role"], "graph_flow_or_dialogue")
            self.assertEqual(rows[3]["role"], "function_invocation")
            self.assertEqual(rows[4]["role"], "helper_without_static_entry_chain")
            self.assertEqual(rows[5]["coverage"], "voice_linked_at_reached_beat")
            self.assertEqual(report["completed_route_observations"], {"jp":1})
            self.assertEqual(next(stream(assets))["runtime"], "not_verified")
