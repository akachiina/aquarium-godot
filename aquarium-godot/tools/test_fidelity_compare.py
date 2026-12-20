import unittest

from fidelity_compare import asset_matrix, compare


class CoverageTests(unittest.TestCase):
    def result(self, sequence, observations, complete=True, **properties):
        case = {"id": "item", "context": "jp/demo:0001", "sequence": sequence,
                "evidence": "capture at frame 14", **properties}
        events = [{"context": case["context"], "id": "item", "kind": kind, "us": time}
                  for kind, time in observations]
        if complete:
            events.append({"context": case["context"], "kind": "context_complete"})
        return compare([case], events)[0]["status"]

    def test_unvisited_is_not_missing(self):
        self.assertEqual(self.result(["draw_submitted"], [], False), "not_verified")

    def test_missing_is_not_unused(self):
        self.assertEqual(self.result(["draw_submitted"], []), "referenced_not_observed_loaded")

    def test_loading_is_not_drawing(self):
        self.assertEqual(self.result(["texture_ready", "draw_submitted"], [("texture_ready", 0)]),
                         "loaded_not_observed_presented")

    def test_order_and_timing(self):
        sequence = ["message_ready", "audio_submitted"]
        self.assertEqual(self.result(sequence, [(sequence[1], 0), (sequence[0], 10)]), "divergent")
        observations = [(sequence[0], 0), (sequence[1], 100)]
        self.assertEqual(self.result(sequence, observations, interval_us=[[10, 20]]), "divergent")
        self.assertEqual(self.result(sequence, observations, interval_us=[[100, 100]]), "matches_reference")


class OccurrenceTests(unittest.TestCase):
    def setUp(self):
        self.case = {"context": "jp/cut", "id": "face/a", "occurrence": "layer20:1",
                     "sequence": ["pixel_match"], "condition": "uncovered",
                     "evidence": {"type": "original_runtime", "source": "capture:03"}}
        self.event = dict(context="jp/cut", id="face/a", occurrence="layer20:1",
                          kind="pixel_match", frame=2, us=10,
                          detail=dict(association="asset_specific", method="masked_atlas_template"))
        self.end = dict(context="jp/cut", kind="context_complete",
                        detail=dict(observers=["pixel_match"], conditions=["uncovered"]))

    def check_case(self, trace, **properties):
        return compare([{**self.case, **properties}], trace)[0]

    def test_identity_and_occurrence(self):
        self.assertEqual(self.check_case([self.event, self.end])["status"], "matches_reference")
        other = dict(self.case, occurrence="layer21:1")
        rows = compare([self.case, other], [self.event, self.end])
        self.assertEqual([r["status"] for r in rows], ["matches_reference", "missing_expected_event"])
        self.assertEqual(self.check_case([dict(self.event, detail={}), self.end])["reason"],
                         "ambiguous_output_identity")

    def test_guards(self):
        self.assertEqual(self.check_case([self.event])["status"], "not_verified")
        self.assertEqual(self.check_case([self.end, self.event])["status"], "not_verified")
        self.assertEqual(self.check_case([self.end, self.end])["status"], "not_verified")
        self.assertEqual(self.check_case([dict(self.end, detail={})])["reason"], "precondition_not_observed")
        self.assertEqual(self.check_case([dict(self.end, detail={"conditions":["uncovered"]})])["reason"],
                         "observer_unavailable")
        self.assertEqual(self.check_case([self.end], evidence=dict(type="inference", source="guess"))["status"],
                         "not_verified")

    def test_unscoped_event_cannot_prove_missing_occurrence(self):
        unbound = {k: v for k, v in self.event.items() if k != "occurrence"}
        self.assertEqual(self.check_case([unbound, self.end])["reason"], "unattributed_occurrence")
        self.assertEqual(self.check_case([dict(unbound, occurrence=""), self.end])["reason"],
                         "unattributed_occurrence")

    def test_negative_window(self):
        self.assertEqual(self.check_case([self.end], sequence=[], forbid=["pixel_match"])["status"],
                         "matches_reference")
        self.assertEqual(self.check_case([self.event, self.end], sequence=[], forbid=["pixel_match"])["status"],
                         "divergent")

    def test_submitted_is_not_visible(self):
        event = dict(self.event, kind="draw_submitted", detail={})
        row = self.check_case([event, self.end], observe_also=["draw_submitted"])
        self.assertEqual(row["status"], "submitted_without_observed_output")
        self.assertEqual(row["output_evidence"], [])

    def test_multiple_sessions_invalid(self):
        session = dict(kind="session", context="")
        with self.assertRaises(ValueError):
            self.check_case([session, self.event, session, self.end])

    def test_asset_aggregation_does_not_promote_all_occurrences(self):
        inventory = {"packs": {"face": {"a": {}, "b": {}}}, "scripts": {
            "jp/cut": {"exact_source_refs": {"face/a": 3}, "exact_cue_refs": {"face/a": 2}}}}
        rows = compare([self.case, dict(self.case, occurrence="layer21")], [self.event, self.end])
        first, second = list(asset_matrix(inventory, rows))
        self.assertEqual(first["asset_specific_output_rows"], 1)
        self.assertEqual(first["exact_original_refs"], 3)
        self.assertEqual(first["statuses"], {"matches_reference": 1, "missing_expected_event": 1})
        self.assertEqual(second["reference"], "no_known_exact_reference")
        self.assertEqual(second["runtime"], "not_verified")


    def test_cross_pack_and_unindexed_references_stay_explicit(self):
        inventory = {"packs": {"face": {"a": {}}, "stand": {"a": {}}}, "scripts": {"s": {
            "exact_source_refs": {"voice/missing.ogg": 1}, "exact_cue_refs": {"face/A": 2}}}}
        rows = {r["asset"]: r for r in asset_matrix(inventory, [])}
        self.assertEqual(rows["face/a"]["exact_imported_refs"], 2)
        self.assertEqual(rows["face/a"]["aliases_observed"], ["face/A"])
        self.assertEqual(rows["stand/a"]["exact_imported_refs"], 0)
        self.assertFalse(rows["voice/missing.ogg"]["in_pac"])
        self.assertEqual(rows["voice/missing.ogg"]["runtime"], "not_verified")


if __name__ == "__main__":
    unittest.main()
