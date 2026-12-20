#!/usr/bin/env python3
"""Compare occurrence-scoped references with opt-in port traces (NDJSON).

A strict reference names context, id, occurrence, sequence (event kinds), and
evidence {type: original_static|original_runtime|inference, source: ...}.
The context_complete event declares detail.observers (healthy event kinds) and
detail.conditions (witnessed preconditions). Positive output probes must name
an asset_specific association and method; silence or arbitrary changing pixels
are not matches. Never combine sessions to fill missing evidence.
"""
import argparse
import json
from collections import Counter, defaultdict
from pathlib import Path

SUBMITTED = {"draw_submitted", "audio_submitted", "video_frame", "message_ready"}
OUTPUT = {"pixel_match", "pcm_match", "video_match"}
LOADED = {"texture_ready", "resource_loaded", "audio_loaded"}
TYPES = {"original_static", "original_runtime", "inference"}


def _sequence_status(case, events):
    expected = case["sequence"]
    kinds = [e["kind"] for e in events]
    if not expected:
        raise ValueError("positive reference sequence must not be empty")
    if expected == kinds:
        windows = case.get("interval_us")
        if windows is not None:
            if len(windows) != len(events) - 1:
                raise ValueError("interval_us needs one range per adjacent event")
            for window, left, right in zip(windows, events, events[1:]):
                if window is not None and not window[0] <= right["us"] - left["us"] <= window[1]:
                    return "divergent"
        return "matches_reference"
    if not events or all(k == "texture_unavailable" for k in kinds):
        return "referenced_not_observed_loaded"
    if LOADED.intersection(kinds) and not (SUBMITTED | OUTPUT).intersection(kinds):
        return "loaded_not_observed_presented"
    if 0 < len(kinds) < len(expected):
        remaining = iter(expected)
        if all(k in remaining for k in kinds):
            return "partial"
    return "divergent"


def _detail(event):
    value = event.get("detail", {})
    return value if isinstance(value, dict) else {}


def _associated(event):
    detail = _detail(event)
    return (detail.get("association") == "asset_specific"
            and isinstance(detail.get("method"), str) and bool(detail["method"].strip()))


def _strict(case, events, completion):
    evidence = case.get("evidence")
    if not (isinstance(evidence, dict) and evidence.get("type") in TYPES and evidence.get("source")):
        return "not_verified", "missing_original_reference"
    if evidence["type"] == "inference":
        return "not_verified", "hypothesis_not_an_oracle"
    if case.get("original_unused"):
        return "unused_by_original", "explicit_original_evidence_only"
    if completion is None:
        return "not_verified", "incomplete_or_repeated_context"
    if case.get("condition") and case["condition"] not in completion.get("conditions", []):
        return "not_verified", "precondition_not_observed"
    expected = case["sequence"]
    forbidden = case.get("forbid", [])
    required = set(case.get("observers", [])) | set(expected) | set(forbidden)
    if not required or not required <= set(completion.get("observers", [])):
        return "not_verified", "observer_unavailable"
    if any(e["kind"] in OUTPUT and not _associated(e) for e in events):
        return "not_verified", "ambiguous_output_identity"
    if any(e["kind"] in forbidden for e in events):
        return "divergent", "forbidden_event_observed"
    if not expected and forbidden:
        return "matches_reference", "absence_in_observed_window"
    if not any(e["kind"] in expected for e in events) and not events:
        # A capable probe saw no event, but cannot deduce *which* earlier stage failed.
        return "missing_expected_event", "complete_observed_window"
    if case.get("interval_us") is not None and any(not isinstance(e.get("us"), (int, float)) for e in events):
        return "not_verified", "timing_was_not_observed"
    status = _sequence_status(case, events)
    if status == "divergent" and OUTPUT.intersection(expected) and not OUTPUT.intersection(
            e["kind"] for e in events) and SUBMITTED.intersection(e["kind"] for e in events):
        return "submitted_without_observed_output", "complete_observed_window"
    return status, "only_properties_declared_in_reference"


def compare(cases, trace):
    """Index only case-relevant event kinds. Consume a single run as an iterator."""
    selectors = defaultdict(set)
    for c in cases:
        key = c["context"], c["id"], c.get("occurrence")
        selectors[key].update(c["sequence"] + c.get("observe_also", []) + c.get("forbid", []))
    strict_kinds = defaultdict(set)
    for (ctx, asset, occurrence), kinds in selectors.items():
        if occurrence is not None:
            strict_kinds[ctx, asset].update(kinds)
    unbound = defaultdict(set)
    selected = defaultdict(list)
    complete = {}
    repeated = set()
    sessions = 0
    for event in trace:
        kind, ctx = event["kind"], event["context"]
        if kind == "session":
            sessions += 1
            if sessions > 1:
                raise ValueError("input contains multiple sessions; supply one trace per invocation")
            continue
        if kind == "context_complete":
            if ctx in complete:
                repeated.add(ctx)
            complete[ctx] = _detail(event)
            continue
        eid = event.get("id")
        occurrence = event.get("occurrence") or _detail(event).get("occurrence") or None
        if occurrence is None and kind in strict_kinds.get((ctx, eid), ()):
            unbound[ctx, eid].add(kind)
        for target in ((None, occurrence) if occurrence is not None else (None,)):
            key = ctx, eid, target
            if kind in selectors.get(key, ()):
                if ctx in complete:
                    repeated.add(ctx)
                selected[key].append(event)
    results = []
    for c in cases:
        ctx, occurrence = c["context"], c.get("occurrence")
        events = selected[ctx, c["id"], occurrence]
        end = complete.get(ctx) if ctx not in repeated else None
        if occurrence is not None:
            status, reason = _strict(c, events, end)
            if unbound.get((ctx, c["id"]), set()) & selectors[ctx, c["id"], occurrence]:
                # Known asset, unknown invocation: cannot prove absence, count or order.
                status, reason = "not_verified", "unattributed_occurrence"
        elif isinstance(c.get("evidence"), dict):
            status, reason = "not_verified", "missing_occurrence"
        elif not c.get("evidence") or end is None:
            status, reason = "not_verified", "missing_reference_or_incomplete_context"
        elif c.get("original_unused"):
            status, reason = "unused_by_original", "legacy_assertion"
        elif c.get("no_implementation") and not SUBMITTED.intersection(e["kind"] for e in events):
            status, reason = "no_corresponding_implementation", "legacy_assertion"
        else:
            status, reason = _sequence_status(c, events), "legacy_sequence_only"
        record = {k: c[k] for k in ("context", "id", "occurrence", "domain", "condition",
                                      "evidence", "source_command", "importer_cue", "asset") if k in c}
        record.update(status=status, reason=reason, expected=c["sequence"],
                      forbidden=c.get("forbid", []), observed=[e["kind"] for e in events])
        if c.get("interval_us") is not None:
            record["expected_intervals_us"] = c["interval_us"]
            record["observed_times_us"] = [e.get("us") for e in events]
        # Capabilities and positive observations are deliberately separate.
        record["context_complete"] = end is not None
        record["capabilities"] = [] if end is None else end.get("observers", [])
        record["original_evidence_type"] = (c["evidence"].get("type", "unknown")
                                             if isinstance(c.get("evidence"), dict)
                                             else "legacy_untyped")
        outputs = [e for e in events if e["kind"] in OUTPUT and _associated(e)]
        record["output_evidence"] = [{"kind": e["kind"], "frame": e.get("frame"),
                                      "us": e.get("us"), "method": _detail(e)["method"]}
                                     for e in outputs]
        results.append(record)
    return results


def asset_matrix(inventory, rows):
    """One row per PAC entry. Counts of exact script references are not runtime uses."""
    refs, cues = Counter(), Counter()
    for script in inventory.get("scripts", {}).values():
        refs.update(script.get("exact_source_refs", {}))
        cues.update(script.get("exact_cue_refs", {}))
    by_asset = defaultdict(list)
    for row in rows:
        by_asset[row.get("asset", row["id"])].append(row)
    entries = {pack + "/" + name: value for pack, files in inventory["packs"].items()
               for name, value in files.items()}
    # The installer stores folded PAC names. Match an exact/case variant only
    # when the corresponding PAC member actually exists, never invent aliases.
    def canonical(id_):
        return id_.lower() if id_.lower() in entries else id_

    folded_refs, folded_cues = Counter(), Counter()
    names = defaultdict(set)
    for original, folded in ((refs, folded_refs), (cues, folded_cues)):
        for id_, count in original.items():
            target = canonical(id_)
            folded[target] += count
            if id_ != target:
                names[target].add(id_)
    indexed = defaultdict(list)
    for id_, cases in by_asset.items():
        if "/" in id_ or any("asset" in row for row in cases):
            indexed[canonical(id_)].extend(cases)
    for asset in sorted(entries.keys() | folded_refs.keys() | folded_cues.keys() | indexed.keys()):
        entry = entries.get(asset, {})
        cases = indexed[asset]
        yield {"asset": asset, "in_pac": asset in entries,
               "aliases_observed": sorted(names[asset]),
               "extraction": entry.get("extraction"), "bytes": entry.get("bytes"),
               "exact_original_refs": folded_refs[asset], "exact_imported_refs": folded_cues[asset],
               "reference": ("exact_script_reference" if folded_refs[asset] else
                             "reference_case" if cases else "no_known_exact_reference"),
               "evaluated_rows": len(cases), "statuses": dict(Counter(c["status"] for c in cases)),
               "asset_specific_output_rows": sum(bool(r["output_evidence"]) for r in cases),
               "runtime": "see_occurrences" if cases else "not_verified"}


def write_summary(path, rows):
    statuses = Counter(r["status"] for r in rows)
    lines = ["# Runtime coverage (scoped reference cases)", "",
             f"Evaluated reference rows: {len(rows)}. "
             "A matching submission is not proof of audiovisual output.", "",
             "| Result | Rows |", "| --- | ---: |"]
    lines.extend(f"| {status} | {count} |" for status, count in sorted(statuses.items()))
    lines += ["", "## Missing, divergent or unverified occurrences", "",
              "| Context | Occurrence | Asset/behavior | Result | Reason |", "| --- | --- | --- | --- | --- |"]
    for row in rows:
        if row["status"] == "matches_reference":
            continue
        cells = (row["context"], row.get("occurrence", "(legacy)"), row["id"],
                 row["status"], row["reason"])
        lines.append("| " + " | ".join(str(v).replace("|", "&#124;").replace("\n", " ") for v in cells) + " |")
    path.write_text("\n".join(lines) + "\n", encoding="utf-8")


def read_trace(path):
    with path.open(encoding="utf-8") as stream:
        for line in stream:
            if line.strip():
                yield json.loads(line)


def write_jsonl(path, rows):
    with path.open("w", encoding="utf-8") as stream:
        for row in rows:
            stream.write(json.dumps(row, ensure_ascii=False, separators=(",", ":")) + "\n")


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("reference", type=Path)
    p.add_argument("trace", type=Path)
    p.add_argument("--occurrences", type=Path, help="write case results as JSONL rather than stdout")
    p.add_argument("--inventory", type=Path, help="source PAC and script inventory")
    p.add_argument("--assets", type=Path, help="write asset matrix as JSONL (requires --inventory)")
    p.add_argument("--summary", type=Path, help="write human-readable status summary (Markdown)")
    args = p.parse_args()
    if bool(args.inventory) != bool(args.assets):
        p.error("--inventory and --assets are used together")
    rows = compare(json.loads(args.reference.read_text(encoding="utf-8")), read_trace(args.trace))
    if args.occurrences:
        write_jsonl(args.occurrences, rows)
    else:
        print(json.dumps(rows, indent=2, ensure_ascii=False))
    if args.summary:
        write_summary(args.summary, rows)
    if args.inventory:
        write_jsonl(args.assets, asset_matrix(json.loads(args.inventory.read_text(encoding="utf-8")), rows))


if __name__ == "__main__":
    main()
