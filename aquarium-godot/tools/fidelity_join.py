#!/usr/bin/env python3
"""Join original call *sites* to import and runtime observations, not to assumed fidelity.

The original row must come from the independent raw scan. Locale is derived
from the actual selected filename in the inventory, not the spelling of a
scene ID. A source PC is a static site, not one unique dynamic activation.
Outputs can be .jsonl.gz to reduce storage.
"""
import argparse
import gzip
import json
from collections import Counter, defaultdict
from pathlib import Path

from fidelity_compare import asset_matrix

FLOW = {"0x057", "0x059", "0x074", "0x075", "0x07F", "0x082", "0x084"}
RAW_CALLS = {"raw_native_call", "raw_function_call"}
ARGUMENTS = {"raw_literal_argument", "raw_sample_name", "raw_music_row", "raw_visual_row"}
RUNTIME = {"model_reached", "presentation_dispatched"}


def handle(path, mode):
    if path.suffix == ".gz":
        return gzip.open(path, mode + "t", encoding="utf-8", compresslevel=1)
    return path.open(mode, encoding="utf-8")


def stream(path):
    with handle(path, "r") as s:
        for line in s:
            if line.strip():
                yield json.loads(line)


def dump(stream_, row):
    stream_.write(json.dumps(row, ensure_ascii=False, separators=(",", ":")) + "\n")


def native_id(n):
    if n is None:
        return ""
    try:
        value = int(n, 0) if isinstance(n, str) else int(n)
    except (ValueError, TypeError):
        return ""
    return f"0x{value:03X}" if value >= 0 else str(value)


def language(ctx):
    part = ctx.partition("/")[0]
    return part if part in {"jp", "en"} else None


def join(inventory, static_path, trace_paths, output, assets_output, case_rows=()):
    owners = defaultdict(list)
    definitions = {}
    for name, script in inventory["scripts"].items():
        lang = language(name)
        if lang and script.get("file"):
            owners["script/" + script["file"].lower()].append((lang, script.get("scope", "")))
        for n, info in script.get("native_calls", {}).items():
            definitions[lang, native_id(n)] = info

    cues, voices = defaultdict(Counter), defaultdict(set)
    local_calls = defaultdict(lambda: defaultdict(set))
    quality = Counter()
    for row in stream(static_path):
        if row["kind"] == "raw_function_call":
            caller = row["occurrence"].partition("@")[0].partition("#fn")[2]
            target = int(row["id"], 16) & 0x7FFF
            local_calls[row["context"]][caller].add(str(target))
        elif row["kind"] == "imported_cue":
            origin = row.get("origin") or {}
            site = origin.get("occurrence")
            n = native_id(origin.get("native"))
            if not site or not n:
                quality["imported_cues_without_source_site"] += 1
            else:
                cues[language(row["context"]), site, n][row["id"]] += 1
        elif row["kind"] == "imported_voice":
            voices[language(row["context"]), row["beat"]].update(row.get("assets", []))

    reachable = defaultdict(set)
    for source, edges in local_calls.items():
        pending = [""]
        while pending:
            current = pending.pop()
            if current not in reachable[source]:
                reachable[source].add(current)
                pending.extend(edges.get(current, ()))
    runtime = defaultdict(lambda: defaultdict(Counter))
    model_scopes = defaultdict(set)
    steps = Counter()
    completed = Counter()
    for path in trace_paths:
        sessions = 0
        for row in stream(path):
            kind = row["kind"]
            ctx = row["context"]
            lang = language(ctx)
            if kind == "session":
                sessions += 1
                if sessions > 1:
                    raise ValueError(f"{path}: concatenated sessions; pass separate trace files")
            elif kind == "context_complete":
                if "model_reached" in row.get("detail", {}).get("observers", []) and "/route/" in ctx:
                    completed[lang] += 1
            elif kind == "trace_truncated":
                quality["truncated_traces"] += 1
            elif kind == "model_step" and lang:
                steps[lang, row["id"]] += 1
            elif kind in RUNTIME:
                n = native_id(row.get("detail", {}).get("native"))
                site = row.get("occurrence")
                if lang and site and n:
                    runtime[lang, site, n][kind][row["id"]] += 1
                    if kind == "model_reached":
                        model_scopes[lang, site, n].add("route" if "/route/" in ctx else
                                                        "isolated" if "/isolated/" in ctx else "other")
                else:
                    quality[kind + "_without_join_key"] += 1

    rollup = defaultdict(Counter)
    source_sites = set()
    kinds = Counter()
    by_asset = defaultdict(Counter)
    associations = defaultdict(Counter)
    output_rows = 0
    with handle(output, "w") as out:
        for row in stream(static_path):
            kind = row["kind"]
            if row.get("evidence_type") == "port_import" or not (
                    kind.startswith(("raw_", "table_")) or kind == "spm_chip_reference"):
                continue
            source, site = row["context"], row["occurrence"]
            n = native_id(row.get("native", row["id"])) if kind in RAW_CALLS | ARGUMENTS else ""
            kinds[kind] += 1
            unique_assets = set(row.get("assets", []))
            # Count a real raw asset reference once, before expanding common files into two locales.
            for asset in unique_assets:
                evidence = "ambiguous" if row.get("ambiguous") else "candidate"
                by_asset[asset][kind + "_" + evidence] += 1
            for asset in set(row.get("conditional_assets", [])):
                by_asset[asset][kind + "_conditional"] += 1
            for lang, scope in owners.get(source) or [("unassigned", "")]:
                key = lang, site, n
                info = definitions.get((lang, n), {})
                translated = cues.get(key, {})
                witnessed = runtime.get(key, {})
                reached = witnessed.get("model_reached", {})
                dispatched = witnessed.get("presentation_dispatched", {})
                body = site.partition("@")[0].partition("#fn")[2]
                no_call_chain = bool(body and body not in reachable.get(source, ()))
                if kind == "raw_function_call":
                    role = "function_invocation"
                elif kind == "raw_native_call":
                    if n in FLOW:
                        role = "graph_flow_or_dialogue"
                    elif scope == "function_library":
                        role = "library_body_not_standalone"
                    elif info.get("declared_gap"):
                        role = "declared_gap"
                    elif info.get("declared_no_effect"):
                        role = "declared_folded_or_no_effect"
                    elif translated:
                        role = "cue_mapped"
                    elif no_call_chain:
                        role = "helper_without_static_entry_chain"
                    else:
                        role = "native_unclassified"
                else:
                    role = kind
                if kind in RAW_CALLS:
                    phase = ("dispatcher_observed" if dispatched else
                             "route_model_reached" if reached and "route" in model_scopes[key] else
                             "isolated_or_other_model_reached" if reached else
                             "cue_emitted_unwitnessed" if translated else
                             "non_cue_or_unresolved")
                    rollup[n, role][phase] += 1
                    source_sites.add((lang, site, n))
                elif kind in ARGUMENTS:
                    phase = ("argument_at_dispatched_call" if dispatched else
                             "argument_at_model_site" if reached else "static_argument")
                elif kind == "raw_voice_tag":
                    beat = row.get("beat", "")
                    registered = voices.get((lang, beat), set())
                    phase = ("voice_linked_at_reached_beat" if registered & unique_assets
                             and steps.get((lang, beat)) else
                             "voice_linked_to_import" if registered & unique_assets else
                             "voice_reference_unresolved")
                elif kind == "raw_expression_row":
                    phase = ("conditional_at_reached_beat" if steps.get((lang, row.get("beat"))) else
                             "conditional_unwitnessed")
                else:
                    phase = "structural_dependency_only"
                record = {"kind": kind, "source": source, "locale": lang, "occurrence": site,
                          "id": row["id"], "role": role, "coverage": phase,
                          "original_evidence_type": row.get("evidence_type", "unspecified")}
                for field in ("argument", "tag", "beat", "assets", "ambiguous", "scope",
                              "conditional_assets", "table", "row", "column", "centiseconds", "page",
                              "image_index", "native", "lexical", "target_table", "target_row"):
                    if field in row:
                        record[field] = row[field]
                if kind in RAW_CALLS | ARGUMENTS:
                    if body:
                        record["local_function_chain"] = ("not_found_from_top_level" if no_call_chain
                                                          else "static_chain_exists")
                    if translated:
                        record["imported_cue_counts"] = dict(translated)
                    if reached:
                        record["model_visits_by_cue"] = dict(reached)
                        record["model_scopes"] = sorted(model_scopes[key])
                    if dispatched:
                        record["dispatches_by_cue"] = dict(dispatched)
                if kind == "raw_voice_tag":
                    record["port_voice_candidates"] = sorted(registered)
                    record["model_beat_visits"] = steps.get((lang, beat), 0)
                if unique_assets and phase in {"argument_at_model_site", "argument_at_dispatched_call",
                                                "voice_linked_at_reached_beat", "voice_linked_to_import"}:
                    label = phase + ("_ambiguous" if row.get("ambiguous") else "_candidate")
                    for asset in unique_assets:
                        associations[asset][label] += 1
                if kind == "raw_expression_row" and phase == "conditional_at_reached_beat":
                    for asset in set(row.get("conditional_assets", [])):
                        associations[asset][phase] += 1
                dump(out, record)
                output_rows += 1
    if assets_output:
        with handle(assets_output, "w") as dest:
            for asset in asset_matrix(inventory, case_rows):
                counts = by_asset.get(asset["asset"], {})
                asset["independent_static_reference_rows"] = dict(counts)
                asset["associated_call_or_beat_rows"] = dict(associations.get(asset["asset"], {}))
                if counts:
                    asset["reference"] = ("original_static_candidate"
                                         if any(k.endswith("_candidate") for k in counts)
                                         else "conditional_static_candidates" if any(k.endswith("_conditional") for k in counts)
                                         else "ambiguous_static_candidates")
                dump(dest, asset)
    return {"schema": 1, "source_input_rows": dict(kinds), "occurrence_output_rows": output_rows,
            "native_role_counts": [{"id": n, "role": role, "counts": dict(rollup[n, role])}
                                   for n, role in sorted(rollup)],
            "completed_route_observations": dict(completed),
            "runtime_sites_not_linked_to_raw_commands": sum(key not in source_sites for key in runtime),
            "imported_sites_not_linked_to_raw_commands": sum(key not in source_sites for key in cues),
            "limitations": dict(quality),
            "meaning": ("Site/locale alignment; counts of model visits can include shared route prefixes. "
                        "No negative conclusion follows from a missing cue/visit. Neither model advancement "
                        "nor dispatch nor literal candidates establish actual audiovisual output.")}


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("inventory", type=Path, help="PAC/script inventory JSON")
    p.add_argument("source", type=Path, help="independent original + import records (.jsonl[.gz])")
    p.add_argument("--trace", action="append", type=Path, default=[], help="single run; repeat for other runs")
    p.add_argument("--occurrences", type=Path, required=True)
    p.add_argument("--summary", type=Path, required=True)
    p.add_argument("--assets", type=Path, help="PAC matrix enriched with original structural references")
    p.add_argument("--case-results", action="append", type=Path, default=[],
                   help="optional strict comparison rows from fidelity_compare --occurrences (one run per file)")
    a = p.parse_args()
    report = join(json.loads(a.inventory.read_text(encoding="utf-8")), a.source, a.trace,
                  a.occurrences, a.assets, (row for f in a.case_results for row in stream(f)))
    a.summary.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
