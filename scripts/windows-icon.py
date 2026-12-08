"""Generate a Windows ICO preserving the canonical alpha, with native DIB small frames."""
import argparse
import io
import struct
from pathlib import Path
from PIL import Image, ImageChops

ROOT = Path(__file__).resolve().parents[1]
SIZES = (16, 24, 32, 48, 64, 128, 256)


def resize_icon(image, size):
    """Lanczos color detail without nonzero alpha outside geometric coverage."""
    result = image.resize((size, size), Image.Resampling.LANCZOS)
    coverage = image.getchannel("A").resize((size, size), Image.Resampling.BOX)
    support = coverage.point(lambda value: 255 if value else 0)
    result.putalpha(ImageChops.multiply(result.getchannel("A"), support))
    return result


def dib_frame(image):
    size = image.width
    stride = ((size + 31) // 32) * 4
    xor, mask = bytearray(), bytearray()
    for y in range(size - 1, -1, -1):
        row = bytearray(stride)
        for x in range(size):
            r, g, b, a = image.getpixel((x, y))
            xor.extend((b, g, r, a))
            if a == 0:
                row[x // 8] |= 0x80 >> (x % 8)
        mask.extend(row)
    return struct.pack("<IiiHHIIiiII", 40, size, size * 2, 1, 32, 0,
                       len(xor), 0, 0, 0, 0) + xor + mask


def write_icon(source, output):
    with Image.open(source) as im:
        original = im.convert("RGBA")
    if original.width != original.height or original.getchannel("A").getextrema() != (0, 255):
        raise ValueError("Canonical logo must be square with transparent and opaque pixels")
    entries, payloads, expected = [], [], {}
    offset = 6 + 16 * len(SIZES)
    for size in SIZES:
        im = resize_icon(original, size)
        expected[size] = im
        if size == 256:
            stream = io.BytesIO()
            im.save(stream, format="PNG")
            data = stream.getvalue()
        else:
            data = dib_frame(im)
        entries.append(struct.pack("<BBBBHHII", size % 256, size % 256, 0, 0, 1, 32, len(data), offset))
        payloads.append(data)
        offset += len(data)
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_bytes(struct.pack("<HHH", 0, 1, len(SIZES)) + b"".join(entries + payloads))
    with Image.open(output) as ico:
        if ico.ico.sizes() != {(s, s) for s in SIZES}:
            raise ValueError("ICO frame sizes changed")
        for size, im in expected.items():
            actual = ico.ico.getimage((size, size)).convert("RGBA")
            if actual.tobytes() != im.tobytes():
                raise ValueError(f"ICO pixel round-trip failed at {size}px")
            if any(actual.getpixel(p)[3] for p in ((0, 0), (size-1, 0), (0, size-1), (size-1, size-1))):
                raise ValueError(f"Opaque ICO corner at {size}px")
    print(f"Verified Windows ICO: {output}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--source", type=Path, default=ROOT / "src-tauri/icons/icon.png")
    parser.add_argument("--output", type=Path, default=ROOT / "src-tauri/icons/icon.ico")
    args = parser.parse_args()
    write_icon(args.source, args.output)
