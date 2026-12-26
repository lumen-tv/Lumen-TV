#!/usr/bin/env python3
"""Draws every Lumen app icon from icon.svg. Needs Google Chrome; run from anywhere.

icon.svg is the master (Hayat, 26 December 2026: someone on a sofa, lit by a blue TV).
"""
import pathlib, re, subprocess, tempfile

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parents[2]
CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
INNER = re.search(r"<svg[^>]*>(.*)</svg>", (HERE / "icon.svg").read_text(), re.S).group(1)
BODY = "#0A0F20"  # sofa


def shot(html, w, h, out, clear=False):
    with tempfile.TemporaryDirectory() as d:
        page = pathlib.Path(d, "p.html")
        page.write_text(f'<!doctype html><meta charset=utf-8><style>html,body{{margin:0;overflow:hidden}}svg{{display:block}}</style>'
                        f'<div style="position:absolute;left:{(max(w, 600) - w) // 2}px;top:{(max(h, 600) - h) // 2}px">{html}</div>')
        big = pathlib.Path(d, "o.png")
        # Chrome won't open very small windows, so small sizes are cut from the middle of a 600 px one.
        W, H = max(w, 600), max(h, 600)
        cmd = [CHROME, "--headless", "--disable-gpu", "--hide-scrollbars", f"--user-data-dir={d}/prof",
               "--force-device-scale-factor=1", f"--window-size={W},{H}", f"--screenshot={big}"]
        if clear:
            cmd.append("--default-background-color=00000000")
        try:
            subprocess.run(cmd + [page.as_uri()], capture_output=True, timeout=25)
        except subprocess.TimeoutExpired:
            pass
        subprocess.run(["sips", "-c", str(h), str(w), str(big), "--out", str(out)],
                       check=True, capture_output=True)


def svg(size, body, box="0 0 1024 1024"):
    return f'<svg xmlns="http://www.w3.org/2000/svg" width="{size}" height="{size}" viewBox="{box}">{body}</svg>'


# iPhone and iPad: the full square, the system rounds it.
shot(svg(1024, INNER), 1024, 1024, ROOT / "ios/Lumen/Resources/Assets.xcassets/AppIcon.appiconset/icon.png")

# Mac: Apple's 824 px rounded body with a shadow, drawn at each size.
mac = ('<defs><clipPath id="mac"><rect width="1024" height="1024" rx="230"/></clipPath>'
       '<filter id="drop" x="-20%" y="-20%" width="140%" height="140%"><feGaussianBlur stdDeviation="12"/></filter></defs>'
       '<rect x="100" y="112" width="824" height="824" rx="185" fill="#000" opacity=".35" filter="url(#drop)"/>'
       f'<g transform="translate(100 100) scale(.8047)"><g clip-path="url(#mac)">{INNER}</g></g>')
for pt in (16, 32, 128, 256, 512):
    for k in (1, 2):
        shot(svg(pt * k, mac), pt * k, pt * k,
             ROOT / f"ios/Mac/MacAssets.xcassets/MacAppIcon.appiconset/icon_{pt}x{pt}@{k}x.png", clear=True)

# Android: 108 dp canvas, the middle 72 dp shows. The room carries on past the edges.
wall = '<rect width="1024" height="1024" fill="url(#wallb)"/>'
assert wall in INNER
wide = ('<radialGradient id="wide" href="#wallb" gradientUnits="userSpaceOnUse" cx="512" cy="430" r="635"/>'
        '<rect x="-256" y="-256" width="1536" height="1536" fill="url(#wide)"/>')
bleed = (f'{INNER.replace(wall, wide)}'
         f'<rect x="-256" y="1020" width="1536" height="260" fill="{BODY}"/>')
shot(svg(432, bleed, "-256 -256 1536 1536"), 432, 432, ROOT / "app/src/main/res/drawable-nodpi/ic_launcher_room.png")

# Google TV banner, 16:9: the logo alone (Hayat, 26 December 2026: no name on it). The room fills the
# card and its edges are lighter than the app icon's, because TVs lift dark blues and the sofa then
# melted into the wall. In drawable-nodpi so a 4K TV gets all of it, not a 320 x 180 copy.
k = .66
room = ('<defs><radialGradient id="room" gradientUnits="userSpaceOnUse" cx="640" cy="328" r="900">'
        '<stop offset="0" stop-color="#5FB6D9"/><stop offset=".3" stop-color="#2C6791"/>'
        '<stop offset=".62" stop-color="#1D3A68"/><stop offset="1" stop-color="#16264B"/></radialGradient></defs>'
        '<rect width="1280" height="720" fill="url(#room)"/>')
shot(f'<svg xmlns="http://www.w3.org/2000/svg" width="1280" height="720" viewBox="0 0 1280 720">{room}'
     f'<g transform="translate({640 - 512 * k} {720 - 1024 * k}) scale({k})">{INNER.replace(wall, "")}</g></svg>',
     1280, 720, ROOT / "app/src/main/res/drawable-nodpi/banner.png")
