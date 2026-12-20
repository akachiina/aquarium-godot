#!/usr/bin/env python3
"""Compare independent reference cases with one or more complete port traces.

A case describes one exercised context (language/beat or UI screen), an asset
or behavior ID, expected event kinds in order, and optionally timing windows in
microseconds between adjacent events. Empty evidence is never proof of disuse.
"""
import argparse
import json
from collections import defaultdict
from pathlib import Path

TERMINAL = {"draw_submitted", "audio_submitted", "video_frame", "message_ready"}


def classify(case, events, complete):
    if case.get("original_unused"):
        return "unused_by_original" if case.get("evidence") else "not_verified"
    if not case.get("evidence") or not complete:
        return "not_verified"
    expected = case["sequence"]
    if not expected:
        raise ValueError("reference sequence must not be empty")
    kinds = [event["kind"] for event in events]
    if expected == kinds:
        windows = case.get("interval_us")
        if windows is not None:
            if len(windows) != len(events) - 1:
                raise ValueError("interval_us must contain one range per adjacent event")
            for low_high, a, b in zip(windows, events, events[1:]):
                if low_high is not None and not low_high[0] <= b["us"] - a["us"] <= low_high[1]:
                    return "divergent"
        # This label covers only the properties the reference explicitly tests.
        return "matches_reference"
    if case.get("no_implementation") and not any(kind in TERMINAL for kind in kinds):
        return "no_corresponding_implementation"
    if not events or all(kind == "texture_unavailable" for kind in kinds):
        return "referenced_not_observed_loaded"
    if "texture_ready" in kinds and not any(kind in TERMINAL for kind in kinds):
        return "loaded_not_observed_presented"
    if 0 < len(kinds) < len(expected):
        it = iter(expected)
        if all(kind in it for kind in kinds):
            return "partial"
    return "divergent"


def compare(cases, trace):
    by_key = defaultdict(list)
    complete = set()
    for event in trace:
        ctx = event["context"]
        if event["kind"] == "context_complete":
            complete.add(ctx)
        else:
            by_key[ctx, event["id"]].append(event)
    results = []
    for case in cases:
        key = case["context"], case["id"]
        events = [e for e in by_key[key] if e["kind"] in
                  set(case["sequence"]) | set(case.get("observe_also", []))]
        results.append({"context": key[0], "id": key[1],
                        "evidence": case.get("evidence"),
                        "status": classify(case, events, key[0] in complete),
                        "observed": [e["kind"] for e in events]})
    return results


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("reference", type=Path, help="JSON array of original evidence cases")
    parser.add_argument("trace", type=Path, help="NDJSON port trace")
    args = parser.parse_args()
    cases = json.loads(args.reference.read_text(encoding="utf-8"))
    trace = [json.loads(line) for line in args.trace.read_text(encoding="utf-8").splitlines() if line]
    print(json.dumps(compare(cases, trace), indent=2, ensure_ascii=False))


if __name__ == "__main__":
    main()
