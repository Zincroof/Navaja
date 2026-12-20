#!/usr/bin/env python3
"""Draws the app icon: the PNGs in AppIcon.appiconset, and Crisp/AppIcon.icon, the layered
light and dark icon for macOS 26, which only Xcode's actool can compile.

    python3 scripts/icon.py [folder for large light and dark previews]
"""
import json, math, pathlib, shutil, subprocess, sys, tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent / "Crisp"
TOOLS = [("yellow", "#FFD054", "#FF9A0A"), ("red", "#FF8E7A", "#F0403E"),
         ("violet", "#C39DFF", "#7748E8"), ("blue", "#6CC0FF", "#126CEE")]
ANGLES = [-5, 26, 57, 88]
BACK = {"light": ("#FFFFFF", "#E7EBF2"), "dark": ("#3F4656", "#14161C")}
# On a 200 point square: the pivot, and a tool's length and half width.
X, Y, LENGTH, H = 62, 138, 98, 18.5
TOOL = (f"M{X-H} {Y} L{X-H} {Y-LENGTH+H} A{H} {H} 0 0 1 {X+H} {Y-LENGTH+H} "
        f"L{X+H} {Y} A{H} {H} 0 0 1 {X-H} {Y} Z")
PIN = f'<circle cx="{X}" cy="{Y}" r="7.5" fill="#fff"/>'


def superellipse():
    points = []
    for k in range(720):
        t = 2 * math.pi * k / 720
        c, s = math.cos(t), math.sin(t)
        points.append(f"{100 + 100 * math.copysign(abs(c) ** .4, c):.3f} {100 + 100 * math.copysign(abs(s) ** .4, s):.3f}")
    return "M" + " L".join(points) + " Z"


def gradient(name, top, bottom):
    return (f'<linearGradient id="{name}" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{top}"/>'
            f'<stop offset="1" stop-color="{bottom}"/></linearGradient>')


def svg(defs, transform, body):
    return ('<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">'
            f'<defs>{defs}</defs><g transform="{transform}">{body}</g></svg>')


def halo(path, color, opacity, start, step):
    """A soft shadow from stacked outlines: the system's SVG renderer has no blur."""
    return "".join(f'<path d="{path}" fill="none" stroke="{color}" stroke-opacity="{opacity}" stroke-width="{start + step * q:.1f}"/>'
                   for q in range(1, 9))


def flat(mode):
    dark, body = mode == "dark", superellipse()
    defs = gradient("back", *BACK[mode]) + "".join(gradient(*tool) for tool in TOOLS)
    art = f'<g transform="translate(0 2)">{halo(body, "#000", .022, 0, 1.1)}</g><path d="{body}" fill="url(#back)"/>'
    if dark:
        art += f'<path d="{body}" transform="translate(1 1) scale(.99)" fill="none" stroke="#fff" stroke-opacity=".16" stroke-width="1.4"/>'
    for angle, (name, _, _) in zip(ANGLES, TOOLS):
        art += (f'<g transform="rotate({angle} {X} {Y})">{halo(TOOL, "#1a1030", .05 if dark else .017, 1, 1.6)}'
                f'<path d="{TOOL}" fill="url(#{name})"/></g>')
    # The shape fills 824 of 1024 points, as in Apple's template.
    return svg(defs, "translate(100 100) scale(4.12)", art + PIN)


def png(text, size, target):
    with tempfile.NamedTemporaryFile("w", suffix=".svg") as source:
        source.write(text)
        source.flush()
        subprocess.run(["sips", "-s", "format", "png", "-z", str(size), str(size), source.name, "--out", str(target)],
                       check=True, stdout=subprocess.DEVNULL)


def layered():
    folder = ROOT / "AppIcon.icon"
    shutil.rmtree(folder, ignore_errors=True)
    (folder / "Assets").mkdir(parents=True)
    for angle, (name, top, bottom) in zip(ANGLES, TOOLS):
        (folder / "Assets" / f"{name}.svg").write_text(svg(gradient("g", top, bottom), "scale(5.12)",
            f'<path d="{TOOL}" fill="url(#g)" transform="rotate({angle} {X} {Y})"/>'))
    (folder / "Assets/pin.svg").write_text(svg("", "scale(5.12)", PIN))

    def fill(mode):
        return {"linear-gradient": ["srgb:" + ",".join(f"{int(c[i:i + 2], 16) / 255:.5f}" for i in (1, 3, 5)) + ",1.00000"
                                    for c in BACK[mode]]}

    def group(*names):
        return {"layers": [{"glass": False, "image-name": f"{n}.svg", "name": n} for n in names],
                "shadow": {"kind": "neutral", "opacity": 0.5}, "translucency": {"enabled": False, "value": 0.5}}
    (folder / "icon.json").write_text(json.dumps({
        "fill-specializations": [{"value": fill("light")}, {"appearance": "dark", "value": fill("dark")}],
        "groups": [group("pin", "blue"), group("violet"), group("red"), group("yellow")],
        "supported-platforms": {"squares": ["macOS"]}}, indent=2) + "\n")


for size in (16, 32, 64, 128, 256, 512, 1024):
    png(flat("light"), size, ROOT / f"Assets.xcassets/AppIcon.appiconset/icon_{size}.png")
layered()
if len(sys.argv) > 1:
    for mode in BACK:
        png(flat(mode), 1024, pathlib.Path(sys.argv[1]) / f"{mode}.png")
