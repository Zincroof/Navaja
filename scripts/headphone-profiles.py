#!/usr/bin/env python3
"""Packs AutoEq's parametric equaliser settings (MIT) into Crisp/Resources/HeadphoneProfiles.bin.

  git clone --depth 1 --filter=blob:none --sparse https://github.com/jaakkopasanen/AutoEq
  (in it) git sparse-checkout set --no-cone '*ParametricEQ.txt'
  scripts/headphone-profiles.py <AutoEq folder>

One line per headphone: name, tab, preamp, then "type frequency gain q" for each filter.
Several people measured the same models; the first source below that has one wins.
"""
import pathlib, re, sys, zlib

SOURCES = ["oratory1990", "crinacle/GRAS", "Rtings", "crinacle", "Super Review", "Headphone.com Legacy", "Innerfidelity"]
root = pathlib.Path(sys.argv[1]) / "results"

def rank(path):
    place = str(path.relative_to(root))
    return next((i for i, source in enumerate(SOURCES) if place.startswith(source)), len(SOURCES)), place

profiles = {}
for path in sorted(root.rglob("*ParametricEQ.txt"), key=rank):
    name = path.parent.name
    if name in profiles:
        continue
    text = path.read_text()
    preamp = re.search(r"Preamp: (-?[\d.]+) dB", text)
    filters = re.findall(r"ON (PK|LSC|HSC) Fc ([\d.]+) Hz Gain (-?[\d.]+) dB Q ([\d.]+)", text)
    if preamp and filters:
        profiles[name] = preamp[1] + "".join(f";{kind[0]} {fc} {gain} {q}" for kind, fc, gain, q in filters)
data = "\n".join(f"{name}\t{value}" for name, value in sorted(profiles.items())).encode()
packer = zlib.compressobj(9, zlib.DEFLATED, -15)  # bare deflate, as Foundation reads it
out = pathlib.Path(__file__).parent.parent / "Crisp/Resources/HeadphoneProfiles.bin"
out.write_bytes(packer.compress(data) + packer.flush())
print(len(profiles), "headphones,", out.stat().st_size, "bytes")
