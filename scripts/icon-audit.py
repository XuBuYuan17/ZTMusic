"""Inspect the canonical brand asset and real package icons without modifying them."""
import argparse
import hashlib
import io
import json
from pathlib import Path
import struct
import subprocess
import zipfile
import xml.etree.ElementTree as ET
import math

from PIL import Image, ImageDraw, ImageOps

ROOT = Path(__file__).resolve().parents[1]
ORIGINAL = ROOT / "public/icon.png"


def frames(path):
    with Image.open(path) as im:
        if im.format == "ICO":
            return [(f"{w}x{h}", im.ico.getimage((w, h)).convert("RGBA")) for w, h in sorted(im.ico.sizes())]
        if im.format == "ICNS":
            return [(str(size), im.icns.getimage(size).convert("RGBA")) for size in im.info["sizes"]]
        return [(f"{im.width}x{im.height}", im.convert("RGBA"))]


def metrics(im):
    alpha = im.getchannel("A")
    hist = alpha.histogram()
    bbox = alpha.point(lambda p: 255 if p >= 128 else 0).getbbox()
    if bbox is None:
        extent = [0, 0]
    else:
        extent = [round((bbox[2] - bbox[0]) / im.width * 100, 2),
                  round((bbox[3] - bbox[1]) / im.height * 100, 2)]
    return dict(size=list(im.size), alpha_bbox=bbox, coverage_percent=extent,
                transparent=hist[0], partial_alpha=sum(hist[1:255]), opaque=hist[255],
                rgba_sha256=hashlib.sha256(im.tobytes()).hexdigest())


def pe_frames(path):
    # Reconstruct each PE icon group from RT_GROUP_ICON (14) and RT_ICON (3),
    # retaining every size instead of asking the Windows shell for a cached image.
    import pefile
    pe = pefile.PE(str(path))
    try:
        pe.parse_data_directories(directories=[pefile.DIRECTORY_ENTRY["IMAGE_DIRECTORY_ENTRY_RESOURCE"]])
        root = getattr(pe, "DIRECTORY_ENTRY_RESOURCE", None)
        if root is None:
            raise ValueError(f"No PE resources: {path}")
        by_type = {entry.id: entry for entry in root.entries if entry.id is not None}
        icons = {}
        for entry in by_type[3].directory.entries:
            for lang in entry.directory.entries:
                data = lang.data.struct
                icons[(entry.id, lang.id)] = pe.get_data(data.OffsetToData, data.Size)
        for entry in by_type[14].directory.entries:
            group = entry.name or entry.id
            for lang in entry.directory.entries:
                data = lang.data.struct
                raw = pe.get_data(data.OffsetToData, data.Size)
                reserved, kind, count = struct.unpack_from("<HHH", raw)
                if reserved != 0 or kind != 1:
                    raise ValueError("Invalid PE icon group")
                for index in range(count):
                    w, h, colors, zero, planes, bits, size, image_id = struct.unpack_from("<BBBBHHIH", raw, 6 + index * 14)
                    image = icons.get((image_id, lang.id))
                    if image is None:
                        image = next((v for (i, _), v in icons.items() if i == image_id), None)
                    if image is None or len(image) != size:
                        raise ValueError("Missing or inconsistent PE icon payload")
                    ico = struct.pack("<HHHBBBBHHII", 0, 1, 1, w, h, colors, zero, planes, bits, size, 22) + image
                    with Image.open(io.BytesIO(ico)) as im:
                        yield f"group-{group}/lang-{lang.id}/{w or 256}x{h or 256}", im.convert("RGBA")
    finally:
        pe.close()


def android_frames(path, aapt2, output):
    # The compiled manifest/resource table identifies the selected launcher layers.
    for name, args in [
        ("manifest", ["dump", "xmltree", str(path), "--file", "AndroidManifest.xml"]),
        ("resources", ["dump", "resources", str(path)]),
    ]:
        result = subprocess.run([aapt2, *args], check=True, capture_output=True)
        (output / f"{path.stem}-{name}.txt").write_bytes(result.stdout)
    with zipfile.ZipFile(path) as apk:
        names = apk.namelist()
        # Also preserve compiled adaptive XML and inspect legacy raster resources.
        for name in names:
            leaf = name.rsplit("/", 1)[-1]
            if not name.startswith("res/"):
                continue
            if leaf.startswith(("ic_launcher", "zt_launcher", "zt_portrait")):
                if leaf.endswith(".xml"):
                    result = subprocess.run([aapt2, "dump", "xmltree", str(path), "--file", name], check=True, capture_output=True)
                    safe = name.replace("/", "_")
                    (output / f"{path.stem}-{safe}.txt").write_bytes(result.stdout)
                elif leaf.endswith((".png", ".webp")):
                    with Image.open(io.BytesIO(apk.read(name))) as im:
                        yield name, im.convert("RGBA")


def contact_sheet(items, output):
    # Same 100px canvas on light/dark surfaces: no cropping or optical enlargement.
    cols, cell_w, cell_h = 3, 260, 156
    rows = (len(items) + cols - 1) // cols
    sheet = Image.new("RGB", (cols * cell_w, rows * cell_h), "#e9e9e9")
    draw = ImageDraw.Draw(sheet)
    for i, (name, im) in enumerate(items):
        x, y = i % cols * cell_w, i // cols * cell_h
        thumb = ImageOps.contain(im, (100, 100), Image.Resampling.LANCZOS)
        for j, bg in enumerate(("#ffffff", "#242424")):
            canvas = Image.new("RGBA", (108, 108), bg)
            canvas.alpha_composite(thumb, ((108-thumb.width)//2, (108-thumb.height)//2))
            sheet.paste(canvas.convert("RGB"), (x + 8 + 116*j, y + 8))
        draw.text((x + 8, y + 121), name[:37], fill="#202020")
        draw.text((x + 8, y + 136), f"{im.width}x{im.height}", fill="#505050")
    sheet.save(output / "comparison.png")


def native_size_sheet(expected, output):
    sizes = (16, 32, 48, 256)
    sheet = Image.new("RGB", (620, 380), "#e8e8e8")
    draw = ImageDraw.Draw(sheet)
    for row, bg in enumerate(("#ffffff", "#242424")):
        y = row * 62
        draw.rectangle((0, y, 619, y+61), fill=bg)
        for col, size in enumerate(sizes[:3]):
            x = 35 + col*145
            im = Image.frombytes("RGBA", (size,size), expected[(size,size)])
            canvas = Image.new("RGBA", (size,size), bg)
            canvas.alpha_composite(im)
            sheet.paste(canvas.convert("RGB"), (x, y+(62-size)//2))
            draw.text((x+56,y+24), f"{size}px", fill="#888888")
    for col, bg in enumerate(("#ffffff", "#242424")):
        im = Image.frombytes("RGBA", (256,256), expected[(256,256)])
        canvas = Image.new("RGBA", (256,256), bg)
        canvas.alpha_composite(im)
        sheet.paste(canvas.convert("RGB"), (col*310+27,124))
    sheet.save(output / "windows-native-sizes.png")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--windows", type=Path, action="append", default=[])
    parser.add_argument("--windows-app", type=Path, action="append", default=[])
    parser.add_argument("--apk", type=Path, action="append", default=[])
    parser.add_argument("--macos-app", type=Path, action="append", default=[])
    parser.add_argument("--aapt2")
    args = parser.parse_args()
    out = args.output
    out.mkdir(parents=True, exist_ok=True)
    original = ORIGINAL.read_bytes()
    master = ROOT / "public/app-icon.png"
    if master.read_bytes() != (ROOT / "src-tauri/icons/icon.png").read_bytes():
        raise SystemExit("Application master differs from Tauri source")
    if master.read_bytes() == original:
        raise SystemExit("Application master must be separate from README Logo")
    items = [("Application master", frames(master)[0][1])]
    for path in [ROOT / "src-tauri/icons" / name for name in ("32x32.png", "128x128.png", "128x128@2x.png", "icon.ico", "icon.icns")]:
        items.extend((f"{path.name} {size}", im) for size, im in frames(path))
    canonical_metrics = metrics(items[0][1])
    for name, im in items[1:]:
        data = metrics(im)
        if min(im.size) >= 128:
            if any(abs(a - b) > 2 for a, b in zip(data["coverage_percent"], canonical_metrics["coverage_percent"])):
                raise SystemExit(f"Unexpected icon geometry: {name}")
            if not data["transparent"] or not data["partial_alpha"]:
                raise SystemExit(f"Lost alpha channel: {name}")
    errors = []
    expected = {im.size: im.tobytes() for _, im in frames(ROOT / "src-tauri/icons/icon.ico")}
    for exe in [*args.windows_app, *args.windows]:
        extracted = list(pe_frames(exe))
        items.extend((f"{exe.name} {name}", im) for name, im in extracted)
        if exe in args.windows_app:
            groups = {}
            for name, im in extracted:
                groups.setdefault(name.rsplit("/", 1)[0], {})[im.size] = im.tobytes()
            if not any(all(group.get(size) == pixels for size, pixels in expected.items()) for group in groups.values()):
                errors.append(f"{exe.name}: no embedded icon group matches the generated ICO")
    # Validate Android foreground geometry against a conservative circular safe zone.
    foreground = ET.parse(ROOT / "src-tauri/android/res/drawable/zt_launcher_foreground.xml").getroot()
    inset = foreground.attrib["{http://schemas.android.com/apk/res/android}inset"]
    scale = 108 * (1 - 2 * float(inset.rstrip("%")) / 100)
    alpha = frames(ROOT / "src-tauri/icons/android-foreground.png")[0][1].getchannel("A")
    w, h = alpha.size
    radius = max((math.hypot((x + 0.5 - w / 2) / w, (y + 0.5 - h / 2) / h) * scale
                  for y in range(h) for x in range(w) if alpha.getpixel((x, y)) > 0), default=0)
    if radius > 33:
        errors.append(f"Android logo exceeds 66dp circular safe zone: radius {radius:.2f}dp")
    for app in args.macos_app:
        import plistlib
        with (app / "Contents/Info.plist").open("rb") as f:
            icon = plistlib.load(f)["CFBundleIconFile"]
        if not icon.endswith(".icns"):
            icon += ".icns"
        items.extend((f"{app.name} {size}", im) for size, im in frames(app / "Contents/Resources" / icon))
    if args.apk and not args.aapt2:
        parser.error("--apk requires --aapt2")
    for apk in args.apk:
        assets = list(android_frames(apk, args.aapt2, out))
        if not assets:
            raise SystemExit(f"No named launcher raster resources in {apk.name}; inspect resource table")
        items.extend((f"{apk.name} {name}", im) for name, im in assets)
    report = {"canonical_sha256": hashlib.sha256(original).hexdigest(), "icons": [],
              "android_foreground_dp": scale, "android_opaque_radius_dp": radius, "errors": errors}
    for i, (name, im) in enumerate(items):
        filename = f"icon-{i:03d}.png"
        im.save(out / filename)
        report["icons"].append(dict(name=name, file=filename, **metrics(im)))
    (out / "report.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
    contact_sheet([("README / unchanged", frames(ORIGINAL)[0][1]), *items], out)
    native_size_sheet(expected, out)
    print(json.dumps(report, indent=2))
    if errors:
        raise SystemExit("; ".join(errors))


if __name__ == "__main__":
    main()
