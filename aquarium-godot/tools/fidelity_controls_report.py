#!/usr/bin/env python3
"""Feed the same original references and independent measured A/B observations to fidelity_compare.

Usage: python3 fidelity_controls_report.py run.json [run2.json ...] --dir output/
Inputs are individual reports from fidelity_controls.gd. Runs are never concatenated.
Original expectations below do not derive from the tested game, graph, or control's verdict.
"""
import argparse
import json
from pathlib import Path

from fidelity_compare import compare

FACES = {"02": ("mar_01_01:0073", "face/f_marine_0101tj3.png", "historical_row", "historical_face"),
         "04": ("mar_01_01:0069", "face/bf_aqua_0101gk2.png", "dialogue", "dialogue_face")}
BOAT = ("marine_3_2.spm", "aqua_1.spm", "fubuki_1.spm")
BONUS = {"music":"02075", "cg":"02074"}
PROOF = {"01": ("original_runtime", "25594.webp; original mar_01_01 SetAnimeObject 20/21/22"),
         "02": ("original_runtime", "25590.webp; native BACKLOG row and stand.dat expression column"),
         "04": ("original_runtime", "25591.webp; ShowFace/HideFace, system.dat 366/367, stand.dat"),
         "03": ("inference", "28 original aqu_01_02 mouse hover frames; hold/release is a port touch contract"),
         "06": ("original_static", "FUN_0058a310 / FUN_005913c0, 0x88 and 0x89, SystemVoiceFileName 27/28")}


def references(locale):
    rows = []
    def case(control, context, asset, site, kind, domain):
        etype, source = PROOF[control]
        r = {"context": f"{locale}/{context}", "id":asset, "occurrence":site,
             "condition":"checkpoint", "sequence":[kind], "domain":domain,
             "evidence":{"type":etype,"source":source}}
        if "/" in asset:
            r["asset"] = asset
        rows.append(r)
    for idx, name in enumerate(BOAT,20):
        case("01", "mar_01_01:0150", "system/"+name, f"layer:{idx}", "nonzero_layer_alpha", "stage_state")
    for key, (ctx, asset, site, kind) in FACES.items():
        case(key,ctx,asset,site,kind,"presentation_state")
    case("03","opening_language","choice_contact","first","confirmed_on_release_only","input_contract")
    for site, clip in BONUS.items():
        case("06","bonus:tabs","system/"+clip+".ogg",site,"pcm_match","audio")
    return rows


def observations(rows):
    events = []
    for r in rows:
        ctx = r["language"]+"/"+r["context"]
        d = r["detail"]
        kinds = []
        def emit(asset, site, kind, detail=None):
            events.append({"kind":kind,"context":ctx,"id":asset,"occurrence":site,"detail":detail or {}})
        valid = r["outcome"] != "unverified"
        if r["id"] == "01":
            kinds = ["nonzero_layer_alpha"]
            for idx, layer in d.get("layers",{}).items():
                if layer["selected"] and layer["alpha"] > 0:
                    emit("system/"+layer["selected"],"layer:"+idx,kinds[0],{"alpha":layer["alpha"]})
        elif r["id"] in FACES:
            _, _, site, kind = FACES[r["id"]]
            kinds = [kind]
            if d.get("selected"):
                emit("face/"+d["selected"],site,kind)
        elif r["id"] == "03":
            kinds = ["confirmed_on_release_only"]
            if d.get("highlight_while_held") and d["decisions_on_down"]==0 and d["decisions_after_up"]==1:
                emit("choice_contact","first",kinds[0])
        elif r["id"] == "06":
            kinds = ["pcm_match"]
            for site in BONUS:
                m = d.get(site,{})
                if (m.get("packets_match") and m["system_voice_bus"] and m["exclusive_player"]
                    and m["tab_reached"] and m["discarded"]==0 and m["reference_onset"]>=0
                    and m["peak"]>0.002 and m["correlation"]>0.94):
                    emit("system/"+m["clip"]+".ogg",site,"pcm_match",
                         {"association":"asset_specific","method":"Ogg packet match + exclusive SystemVoice + correlated reference PCM"})
        if valid and kinds:
            events.append({"context":ctx,"kind":"context_complete",
                           "detail":{"conditions":["checkpoint"],"observers":kinds}})
    return events


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("measurements",type=Path,nargs="+")
    p.add_argument("--dir",required=True,type=Path)
    a=p.parse_args()
    a.dir.mkdir(parents=True,exist_ok=True)
    for input_file in a.measurements:
        raw=json.loads(input_file.read_text())
        events=observations(raw["rows"])
        ctxs={r["language"]+"/"+r["context"] for r in raw["rows"]}
        locales={r["language"] for r in raw["rows"]}
        if len(locales)!=1:
            raise ValueError("expected one locale per process")
        refs=[r for r in references(next(iter(locales))) if r["context"] in ctxs]
        # Every suite gets a declared set even if its input scene failed to start.
        if any(r["id"] in FACES or r["id"]=="01" for r in raw["rows"]):
            refs=[r for r in references(next(iter(locales))) if "/mar_01_01:" in r["context"] or r["context"] in ctxs]
        for suffix, items in [("trace.ndjson",events),("cases.jsonl",compare(refs,events))]:
            (a.dir/(input_file.stem+"."+suffix)).write_text("".join(json.dumps(x,sort_keys=True)+"\n" for x in items))
        (a.dir/(input_file.stem+".refs.json")).write_text(json.dumps(refs,indent=2)+"\n")


if __name__=="__main__":
    main()
