import unittest

from fidelity_compare import compare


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


if __name__ == "__main__":
    unittest.main()
