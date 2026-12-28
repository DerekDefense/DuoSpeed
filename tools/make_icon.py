#!/usr/bin/env python3
"""Writes the icon in the format of Apple's Icon Composer, and the README's picture of it:   tools/make_icon.py [CHROMIUM]
The colours are DuoLight's and DuoLoader's Sunset. The picture needs Chromium."""
import json, math, os, pathlib, shutil, subprocess, sys, tempfile

ROOT = pathlib.Path(__file__).resolve().parents[1]
TOP, LOW, DARK_TOP, DARK_LOW = "#ffb25e", "#f03a70", "#65233a", "#1d0712"

def parts(c): return [int(c[i:i + 2], 16) / 255 for i in (1, 3, 5)]
def mix(a, b, t): return "#" + "".join(f"{round((x * (1 - t) + y * t) * 255):02x}" for x, y in zip(parts(a), parts(b)))
def says(c, alpha=1): return "extended-srgb:" + ",".join(f"{v:.5f}" for v in parts(c) + [alpha])
def fill(top, low=None, alpha=1): return {"solid": says(top, alpha)} if low is None else {"linear-gradient": [says(top, alpha), says(low, alpha)]}

def at(angle, r, x=512, y=590):
    """A point on the dial. 0 is to the right, and the angle grows clockwise."""
    return f"{x + r * math.cos(math.radians(angle)):.1f} {y + r * math.sin(math.radians(angle)):.1f}"

# A speedometer: the dial, and a needle near the top of it
DRAWING = {
    "dial": f'<path d="M{at(150, 310)}A310 310 0 1 1 {at(30, 310)}" fill="none" stroke="#fff" stroke-width="100" stroke-linecap="round"/>',
    "needle": f'<path d="M{at(-45, 232)}L{at(45, 56)}A56 56 0 1 1 {at(-135, 56)}Z" fill="#fff" stroke="#fff" stroke-width="22" stroke-linejoin="round"/>',
}
#            light                                        dark
LOOKS = {
    "dial":   (fill("#ffffff", alpha=.78),                fill(mix(TOP, LOW, .2), LOW)),
    "needle": (fill("#ffffff"),                           fill(mix(TOP, "#ffffff", .65), mix(TOP, "#ffffff", .2))),
}

def layer(name, light, dark):
    return {"fill-specializations": [{"value": light}, {"appearance": "dark", "value": dark}], "glass": True, "image-name": f"{name}.svg", "name": name}

def write(folder):
    glass = {"needle": (.5, .2), "dial": (.4, .4)}      # shadow, translucency
    groups = [{"layers": [layer(n, *LOOKS[n])], "shadow": {"kind": "neutral", "opacity": glass[n][0]},
               "translucency": {"enabled": True, "value": glass[n][1]}} for n in ("needle", "dial")]
    shutil.rmtree(folder, ignore_errors=True); (folder / "Assets").mkdir(parents=True)
    for name, body in DRAWING.items(): (folder / "Assets" / f"{name}.svg").write_text(f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024">{body}</svg>\n')
    (folder / "icon.json").write_text(json.dumps({
        "fill-specializations": [{"value": fill(TOP, LOW)}, {"appearance": "dark", "value": fill(DARK_TOP, DARK_LOW)}],
        "groups": groups, "supported-platforms": {"squares": ["iOS"]}}, indent=2) + "\n")

def draw(picture, chromium):
    """The light look, flat, with round corners and nothing outside them."""
    art = DRAWING["dial"].replace('stroke="#fff"', 'stroke="#fff" opacity=".82"') + DRAWING["needle"]
    svg = (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="512" height="512">'
           f'<defs><linearGradient id="g" x1="0" y1="0" x2="0" y2="1"><stop stop-color="{TOP}"/><stop offset="1" stop-color="{LOW}"/></linearGradient>'
           f'<filter id="s" x="-20%" y="-20%" width="140%" height="140%"><feDropShadow dy="16" stdDeviation="22" flood-color="#5a0f2a" flood-opacity=".3"/></filter></defs>'
           f'<rect width="1024" height="1024" rx="232" fill="url(#g)"/><g filter="url(#s)">{art}</g></svg>')
    with tempfile.TemporaryDirectory() as d:
        page = pathlib.Path(d) / "icon.html"
        page.write_text(f'<body style="margin:0">{svg}</body>')
        subprocess.run([chromium, "--headless", "--no-sandbox", "--hide-scrollbars", "--default-background-color=00000000",
                        "--window-size=512,512", f"--screenshot={picture}", page.as_uri()], check=True, capture_output=True)

if __name__ == "__main__":
    write(ROOT / "App/AppIcon.icon")
    chromium = sys.argv[1] if len(sys.argv) > 1 else shutil.which("chromium") or os.environ.get("CHROMIUM")
    if chromium: draw(ROOT / "docs/images/icon.png", chromium)
