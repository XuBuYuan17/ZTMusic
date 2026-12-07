"""Build application icon resources from the unmodified README Logo.

Python 3 + Pillow 11.3.0. All calculations include alpha > 0, not just
the opaque pixels. The rounded-rectangle distance is measured in pixels.
"""
import argparse
import hashlib
import importlib.util
import json
import math
from pathlib import Path
import tempfile
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "public/icon.png"
N, R, GAP, TARGET = 1024, 224, 24, 0.94
RESAMPLE = Image.Resampling.LANCZOS


def distance(x, y, n=N, r=R):
    """Signed Euclidean clearance inside a rounded rectangle."""
    qx, qy = abs(x - n / 2) - (n / 2 - r), abs(y - n / 2) - (n / 2 - r)
    return r - (math.hypot(max(qx, 0), max(qy, 0)) + min(max(qx, qy), 0))


def outline(alpha):
    # A convex safe region contains the entire row if it contains both ends.
    w, h = alpha.size
    raw = alpha.tobytes()
    corners = []
    for y in range(h):
        row = raw[y*w:(y+1)*w]
        left = len(row) - len(row.lstrip(b"\0"))
        if left == w:
            continue
        right = len(row.rstrip(b"\0"))
        corners.extend((x, yy) for x in (left, right) for yy in (y, y+1))
    if not corners:
        raise ValueError("Empty alpha contour")
    return corners


def centroid(alpha):
    w, h = alpha.size
    data = alpha.tobytes()
    total = sum(data)
    return (sum((i % w + .5) * a for i, a in enumerate(data)) / total,
            sum((i // w + .5) * a for i, a in enumerate(data)) / total)


def place_logo(logo, clearance, maximum, required, optical_limit=16):
    """Find a near-maximum uniform fit, then validate the resampled silhouette."""
    w, h = logo.size
    points = outline(logo.getchannel("A"))
    cx, cy = centroid(logo.getchannel("A"))
    # Small alpha-mass correction, constrained to avoid an eccentric silhouette.
    ideal = tuple(max(-optical_limit, min(optical_limit, d * maximum))
                  for d in (w/2-cx, h/2-cy))
    def fit(dx, dy):
        lo, hi = 0., maximum
        for _ in range(27):
            s = (lo + hi) / 2
            if all(clearance(N/2+dx+(x-w/2)*s, N/2+dy+(y-h/2)*s) >= required+2
                   for x, y in points):
                lo = s
            else:
                hi = s
        return lo
    # Compare centered and optical positions; preserve at least 99.5% of the
    # best sampled scale, preferring the most visually balanced solution.
    offsets = [(x, y) for x in range(-optical_limit, optical_limit+1, 8)
               for y in range(-optical_limit, optical_limit+1, 8)]
    offsets += [(0, 0), ideal]
    fits = [(fit(x, y), x, y) for x, y in offsets]
    best = max(s for s, _, _ in fits)
    s, dx, dy = min((v for v in fits if v[0] >= best*.995),
                   key=lambda v: (math.hypot(v[1]-ideal[0], v[2]-ideal[1]), -v[0]))
    while s > 0:
        size = (max(1, round(w*s)), max(1, round(h*s)))
        x, y = round((N-size[0])/2+dx), round((N-size[1])/2+dy)
        if x < 0 or y < 0 or x+size[0] > N or y+size[1] > N:
            s *= .997
            continue
        resized = logo.resize(size, RESAMPLE)
        layer = Image.new("RGBA", (N, N))
        layer.alpha_composite(resized, (x, y))
        alpha = layer.getchannel("A")
        minimum = min(clearance(px, py) for px, py in outline(alpha))
        if minimum >= required:
            bbox = alpha.getbbox()
            return layer, {"bbox": list(bbox), "scale": s, "offset": [dx, dy],
                           "coverage_percent": [round((bbox[2]-bbox[0])/N*100, 3),
                                                round((bbox[3]-bbox[1])/N*100, 3)],
                           "minimum_clearance_px": round(minimum, 4)}
        s *= .997
    raise ValueError("Unable to fit the complete alpha silhouette")


def plate(radius=R):
    # 4x coverage sampling with BOX prevents Lanczos ringing beyond the shape.
    q = 4
    mask = Image.new("L", (N*q, N*q))
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, N*q-1, N*q-1), radius*q, fill=255)
    result = Image.new("RGBA", (N, N), "white")
    result.putalpha(mask.resize((N, N), Image.Resampling.BOX))
    return result


def save_png(image, path):
    path.parent.mkdir(parents=True, exist_ok=True)
    image.save(path, format="PNG", optimize=True)


def generate(root):
    source_bytes = SOURCE.read_bytes()
    with Image.open(SOURCE) as im:
        original = im.convert("RGBA")
    if original.getchannel("A").getextrema() != (0, 255):
        raise ValueError("Original Logo must retain transparent and opaque pixels")
    bbox = original.getchannel("A").getbbox()
    logo = original.crop(bbox)
    layer, geometry = place_logo(logo, distance, TARGET*N/max(logo.size), GAP)
    master = plate()
    master.alpha_composite(layer)
    if master.size != (N, N) or any(master.getpixel(p)[3] for p in
                                    ((0,0),(0,N-1),(N-1,0),(N-1,N-1))):
        raise ValueError("Invalid transparent master corners")
    icons = root / "src-tauri/icons"
    save_png(master, root / "public/app-icon.png")
    save_png(master, icons / "icon.png")
    # Native Windows frames: BGRA + AND mask for 16..128, PNG for 256.
    spec = importlib.util.spec_from_file_location("windows_icon", ROOT / "scripts/windows-icon.py")
    windows = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(windows)
    resize = windows.resize_icon
    save_png(resize(master, 128), root / "public/favicon.png")
    for size, name in ((32, "32x32.png"), (128, "128x128.png"), (256, "128x128@2x.png")):
        save_png(resize(master, size), icons / name)
    windows.write_icon(icons / "icon.png", icons / "icon.ico")
    master.save(icons / "icon.icns", format="ICNS",
                append_images=[resize(master, size) for size in (32,64,128,256,512,1024)])
    # Android adaptive launchers use an OS-selected mask, not the desktop plate.
    # The 66dp safe circle inside the 108dp layer protects the original Logo.
    circle = lambda x, y: 33*N/108 - math.hypot(x-N/2, y-N/2)
    foreground, adaptive = place_logo(logo, circle, N/max(logo.size), 2, optical_limit=8)
    save_png(foreground, icons / "android-foreground.png")
    # Legacy round icon must also fit a circle, independently of adaptive masks.
    round_layer, _ = place_logo(logo, lambda x,y: N/2-math.hypot(x-N/2,y-N/2),
                                TARGET*N/max(logo.size), GAP)
    round_icon = plate(N//2)
    round_icon.alpha_composite(round_layer)
    for density, legacy, adaptive_size in (("mdpi",48,108),("hdpi",72,162),
                                           ("xhdpi",96,216),("xxhdpi",144,324),
                                           ("xxxhdpi",192,432)):
        path = icons / "android" / ("mipmap-"+density)
        save_png(resize(master, legacy), path / "ic_launcher.png")
        save_png(resize(round_icon, legacy), path / "ic_launcher_round.png")
        save_png(resize(foreground, adaptive_size),
                 path / "ic_launcher_foreground.png")
    if SOURCE.read_bytes() != source_bytes:
        raise ValueError("README Logo changed during generation")
    return {"source_sha256": hashlib.sha256(source_bytes).hexdigest(),
            "source_alpha_bbox": list(bbox), "canvas": [N,N], "radius_px": R,
            "target_percent": TARGET*100, "desktop": geometry, "android": adaptive}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    if args.check:
        with tempfile.TemporaryDirectory() as temp:
            generated = Path(temp)
            report = generate(generated)
            for path in generated.rglob("*"):
                if not path.is_file():
                    continue
                target = ROOT / path.relative_to(generated)
                if not target.exists() or target.read_bytes() != path.read_bytes():
                    raise SystemExit(f"Stale application icon: {target.relative_to(ROOT)}")
    else:
        report = generate(ROOT)
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
