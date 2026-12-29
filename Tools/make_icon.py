#!/usr/bin/env python3
"""Generate a minimal flat 索引中心 app icon."""

from pathlib import Path
import shutil
import subprocess

from PIL import Image, ImageDraw


ROOT = Path(__file__).resolve().parents[1]
RESOURCES = ROOT / "Resources"
ICONSET = ROOT / ".build" / "AppIcon.iconset"

# Draw at 2x and downsample, so the small sizes stay clean.
S = 2048
U = S / 1024.0


def u(value):
    return int(round(value * U))


def main():
    RESOURCES.mkdir(parents=True, exist_ok=True)
    if ICONSET.exists():
        shutil.rmtree(ICONSET)
    ICONSET.mkdir(parents=True, exist_ok=True)

    canvas = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    draw = ImageDraw.Draw(canvas)

    # Flat warm-paper rounded square; no gradient, shadow, or decoration.
    draw.rounded_rectangle(
        [u(100), u(100), u(924), u(924)],
        radius=u(186),
        fill=(246, 245, 240, 255),
    )
    draw.rounded_rectangle(
        [u(102), u(102), u(922), u(922)],
        radius=u(184),
        outline=(219, 216, 207, 255),
        width=u(1.5),
    )

    # Three plain index lines. The first is the active entry.
    bars = [
        (319, 440, (0, 122, 255, 255)),
        (469, 300, (42, 43, 46, 255)),
        (619, 360, (42, 43, 46, 255)),
    ]
    for top, width, color in bars:
        draw.rounded_rectangle(
            [u(292), u(top), u(292 + width), u(top + 86)],
            radius=u(43),
            fill=color,
        )

    master = canvas.resize((1024, 1024), Image.Resampling.LANCZOS)
    master.save(RESOURCES / "AppIcon-1024.png")

    sizes = [
        ("icon_16x16.png", 16),
        ("icon_16x16@2x.png", 32),
        ("icon_32x32.png", 32),
        ("icon_32x32@2x.png", 64),
        ("icon_128x128.png", 128),
        ("icon_128x128@2x.png", 256),
        ("icon_256x256.png", 256),
        ("icon_256x256@2x.png", 512),
        ("icon_512x512.png", 512),
        ("icon_512x512@2x.png", 1024),
    ]
    for name, size in sizes:
        master.resize((size, size), Image.Resampling.LANCZOS).save(ICONSET / name)

    subprocess.run(
        ["iconutil", "-c", "icns", str(ICONSET), "-o", str(RESOURCES / "AppIcon.icns")],
        check=True,
    )
    print("Wrote", RESOURCES / "AppIcon.icns")


if __name__ == "__main__":
    main()
