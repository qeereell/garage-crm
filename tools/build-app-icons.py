"""Rebuild the platform icon resources from the approved garage mark."""

import json
import re
from pathlib import Path

from PIL import Image, ImageDraw


ROOT = Path(__file__).resolve().parents[1]
GRAPHITE = "#343E4A"
WINDOWS_SIZES = (16, 20, 24, 30, 32, 36, 40, 48, 60, 64, 72, 80, 96, 128, 256)
RESAMPLE = Image.Resampling.LANCZOS
GARAGE_LINES = (
    ((7, 43), (7, 20), (27, 8), (47, 20), (47, 43), (7, 43)),
    ((14, 43), (14, 25), (40, 25), (40, 43)),
    ((14, 31), (40, 31)),
    ((14, 37), (40, 37)),
    ((24, 20), (30, 20)),
)


def icon(size, *, background="tile", mark_scale=None):
    canvas = size * 4
    image = Image.new("RGBA", (canvas, canvas))
    draw = ImageDraw.Draw(image)
    if background == "tile":
        inset = round(canvas * 0.03)
        draw.rounded_rectangle(
            (inset, inset, canvas - inset - 1, canvas - inset - 1),
            radius=round(canvas * 0.224),
            fill=GRAPHITE,
        )
    elif background == "full":
        draw.rectangle((0, 0, canvas - 1, canvas - 1), fill=GRAPHITE)

    scale = mark_scale or (0.77 if size <= 32 else 0.70)
    unit = canvas * scale / 54
    margin = (canvas - unit * 54) / 2
    width = max(1, round(unit * (4 if size <= 20 else 3.35 if size <= 32 else 2.8)))
    radius = width / 2
    for line in GARAGE_LINES:
        if size <= 20 and line == GARAGE_LINES[-1]:
            continue
        points = [(round(margin + x * unit), round(margin + y * unit)) for x, y in line]
        draw.line(points, fill="white", width=width, joint="curve")
        for x, y in (points[0], points[-1]):
            draw.ellipse((x - radius, y - radius, x + radius, y + radius), fill="white")
    return image.resize((size, size), RESAMPLE)


def ios_icons():
    directory = ROOT / "ios/Runner/Assets.xcassets/AppIcon.appiconset"
    manifest = json.loads((directory / "Contents.json").read_text(encoding="utf-8"))
    for entry in manifest["images"]:
        pixels = round(float(entry["size"].split("x")[0]) * int(entry["scale"][0]))
        icon(pixels, background="full").convert("RGB").save(directory / entry["filename"])


def main():
    icon(1024).save(ROOT / "assets/app_icon.png")
    frames = [icon(pixels) for pixels in WINDOWS_SIZES]
    frames[-1].save(
        ROOT / "windows/runner/resources/app_icon.ico",
        sizes=[frame.size for frame in frames],
        append_images=frames[:-1],
    )

    android = ROOT / "android/app/src/main/res"
    for density, pixels in (("mdpi", 48), ("hdpi", 72), ("xhdpi", 96),
                            ("xxhdpi", 144), ("xxxhdpi", 192)):
        icon(pixels).save(android / f"mipmap-{density}/ic_launcher.png")
        icon(pixels * 9 // 4, background=None, mark_scale=0.55).save(
            android / f"drawable-{density}/ic_launcher_foreground.png",
        )
    ios_icons()

    macos = ROOT / "macos/Runner/Assets.xcassets/AppIcon.appiconset"
    for image_path in macos.glob("app_icon_*.png"):
        pixels = int(re.search(r"(\d+)$", image_path.stem)[1])
        icon(pixels).save(image_path)

    web = ROOT / "web"
    icon(32).save(web / "favicon.png")
    for pixels in (192, 512):
        icon(pixels).save(web / f"icons/Icon-{pixels}.png")
        icon(pixels, background="full", mark_scale=0.68).convert("RGB").save(
            web / f"icons/Icon-maskable-{pixels}.png",
        )


if __name__ == "__main__":
    main()
