#!/usr/bin/env python3
"""Export named XCTest screenshot attachments as opaque App Store PNGs.

Usage: python3 scripts/export-app-store-screenshots.py <result.xcresult> iphone|ipad|macos [--output-dir DIR]
Requires Pillow (python3 -m pip install Pillow).
"""

import argparse
import json
from pathlib import Path
import re
import subprocess
import tempfile

from PIL import Image

EXPECTED_SIZES = {
    "iphone": (1320, 2868),
    "ipad": (2064, 2752),
    "macos": (2880, 1800),
}

OUTPUT_SIZES = {
    "iphone": (1242, 2688),
    "ipad": (2064, 2752),
    "macos": (2880, 1800),
}


def flatten_opaque_rgb(image: Image.Image) -> Image.Image:
    """Composite any transparent/corner pixels onto each quadrant's adjacent interior color."""
    if image.mode not in ("RGBA", "LA"):
        return image.convert("RGB")
    rgba = image.convert("RGBA")
    width, height = rgba.size
    inset_x = min(48, width // 4)
    inset_y = min(48, height // 4)
    half_w = width // 2
    half_h = height // 2

    quadrants = [
        ((0, 0, half_w, half_h), (inset_x, inset_y)),
        ((half_w, 0, width, half_h), (width - 1 - inset_x, inset_y)),
        ((0, half_h, half_w, height), (inset_x, height - 1 - inset_y)),
        ((half_w, half_h, width, height), (width - 1 - inset_x, height - 1 - inset_y)),
    ]
    background = Image.new("RGBA", (width, height), (255, 255, 255, 255))
    for box, sample_xy in quadrants:
        r, g, b, _ = rgba.getpixel(sample_xy)
        patch = Image.new("RGBA", (box[2] - box[0], box[3] - box[1]), (r, g, b, 255))
        background.paste(patch, (box[0], box[1]))
    return Image.alpha_composite(background, rgba).convert("RGB")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("result", help="Path to the .xcresult bundle")
    parser.add_argument("device", choices=sorted(EXPECTED_SIZES), help="Target App Store device class")
    parser.add_argument("--output-dir", type=Path, help="Optional output directory override")
    args = parser.parse_args()

    expected_size = EXPECTED_SIZES[args.device]
    output_size = OUTPUT_SIZES[args.device]
    root = args.output_dir or (Path(__file__).resolve().parents[1] / "app-store-screenshots" / args.device)
    captures = {}
    with tempfile.TemporaryDirectory() as temporary:
        subprocess.run([
            "xcrun", "xcresulttool", "export", "attachments", "--path", args.result,
            "--output-path", temporary,
        ], check=True)
        directory = Path(temporary)
        for test in json.loads((directory / "manifest.json").read_text()):
            for attachment in test["attachments"]:
                match = re.match(r"appstore-(light|dark)-(\d{2}-[a-z]+)_",
                                 attachment["suggestedHumanReadableName"])
                if not match:
                    continue
                appearance, name = match.groups()
                with Image.open(directory / attachment["exportedFileName"]) as image:
                    if image.size != expected_size:
                        raise ValueError(f"Unexpected dimensions for {appearance}/{name}: {image.size}")
                    capture = flatten_opaque_rgb(image)
                    if capture.size != output_size:
                        capture = capture.resize(output_size, Image.Resampling.LANCZOS)
                    captures[(appearance, name)] = capture
        if len(captures) != 10:
            raise ValueError(f"Expected 10 captures for {args.device}, got {len(captures)}")
        for (appearance, name), image in captures.items():
            destination = root / appearance / f"{name}.png"
            destination.parent.mkdir(parents=True, exist_ok=True)
            image.save(destination, optimize=True)
            print(destination)


if __name__ == "__main__":
    main()
