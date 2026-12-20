#!/usr/bin/env python3
"""Offline witness for one named resource in one rendered frame (Pillow).

Use lossless, aligned opaque crops from the same viewport geometry/scale and
animation phase. POS and NEG must differ only in the named asset/state: e.g.
a verified original frame with its portrait and its independently established
clean plate. Do not compare unrelated gameplay frames or resize to fit.
The caller must first establish the crop's identity and visibility; untested
cases, clips, timings and physical display output are not certified.

Example:
  python fidelity_pixels.py positive.png absent.png port.png --rect 100 220 40 32 \
    --context jp/checkpoint --id face/example.png --occurrence scene@123 --us 120000
Output is one NDJSON event. Only exit 0 is a positive observed match; exit 1
means the verified negative is closer; exit 2 is inconclusive. Only report a
healthy comparator observer for the exact capture window with known origin,
valid timing, discriminating references and successful frame capture.
"""
import argparse
import hashlib
import json
import sys
from pathlib import Path

from PIL import Image


def sample(path, rect):
    with Image.open(path) as im:
        if rect:
            x, y, w, h = rect
            if min(x, y) < 0 or min(w, h) < 1 or x+w > im.width or y+h > im.height:
                raise ValueError("crop outside image")
            im = im.crop((x, y, x+w, y+h))
        if im.width * im.height > 512 * 512:
            raise ValueError("select a discriminating crop of at most 262144 pixels")
        if im.convert("RGBA").getchannel("A").getextrema() != (255, 255):
            raise ValueError("capture must be composited on an opaque background")
        return im.convert("RGB")


def witness(positive, negative, actual, tolerance=12):
    if not 0 <= tolerance <= 32:
        raise ValueError("channel tolerance must be 0..32")
    if positive.size != negative.size or actual.size != positive.size:
        raise ValueError("crop dimensions differ; no automatic alignment")
    buffers = [img.tobytes() for img in (positive, negative, actual)]
    pixels = zip(*(zip(*[iter(raw)] * 3) for raw in buffers))
    tested = pos = neg = 0
    colors = set()
    for a, b, c in pixels:
        if max(abs(x-y) for x,y in zip(a,b)) < max(24, 2*tolerance+1):
            continue
        tested += 1
        colors.add(tuple(x//16 for x in a))
        pos += max(abs(x-y) for x,y in zip(a,c)) <= tolerance
        neg += max(abs(x-y) for x,y in zip(b,c)) <= tolerance
    details = {"size": list(positive.size), "support": tested, "colors": len(colors),
               "positive_hits": pos, "negative_hits": neg, "tolerance": tolerance,
               "rgb_sha256": [hashlib.sha256(raw).hexdigest() for raw in buffers]}
    if tested < 64 or len(colors) < 6:
        return "pixel_unverified", dict(details, reason="nondiscriminating_controls")
    if pos >= .90 * tested:
        return "pixel_match", dict(details, association="asset_specific",
                                   method="aligned_positive_vs_negative_rgb")
    if neg >= .90 * tested:
        return "pixel_negative_control_match", details
    return "pixel_unverified", dict(details, reason="ambiguous_capture")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    for name in ("positive", "negative", "candidate"):
        parser.add_argument(name, type=Path)
    parser.add_argument("--rect", type=int, nargs=4, metavar=("X","Y","W","H"))
    parser.add_argument("--tolerance", type=int, default=12)
    for name in ("context","id","occurrence"):
        parser.add_argument("--"+name, required=True)
    parser.add_argument("--us", type=int, required=True, help="capture time in this run, microseconds")
    args = parser.parse_args()
    try:
        if args.us < 0 or len({p.resolve() for p in (args.positive,args.negative,args.candidate)}) < 3:
            raise ValueError("use separate capture paths and a nonnegative capture timestamp")
        kind, info = witness(*(sample(p, args.rect) for p in
                               (args.positive, args.negative, args.candidate)), args.tolerance)
    except (OSError, ValueError) as error:
        kind, info = "pixel_unverified", {"reason":str(error)}
    print(json.dumps({"kind":kind,"context":args.context,"id":args.id,
                      "occurrence":args.occurrence,"us":args.us,"detail":info}))
    return {"pixel_match":0, "pixel_negative_control_match":1}.get(kind,2)


if __name__ == "__main__":
    sys.exit(main())
