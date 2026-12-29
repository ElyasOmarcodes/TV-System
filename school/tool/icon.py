"""Draws the mark of the program (`Mark` in lib/ui/mark.dart) in every size Android, Windows and the web ask for.

    python tool/icon.py     # needs Pillow
"""
from pathlib import Path

from PIL import Image, ImageDraw

HERE = Path(__file__).resolve().parents[1]
# The dawn: `Accent.all.first.silk` in lib/ui/look.dart, from the lower left to the upper right.
DAWN = [(0x3A, 0x14, 0x78), (0xA6, 0x2B, 0xB5), (0xFF, 0x5F, 0x7E), (0xFF, 0xB6, 0x5C)]
WHITE = (255, 255, 255, 255)


def dawn(n: int) -> Image.Image:
    small = Image.new("RGB", (128, 128))
    for y in range(128):
        for x in range(128):
            t = (x + 127 - y) / 254 * (len(DAWN) - 1)
            i = min(int(t), len(DAWN) - 2)
            small.putpixel((x, y), tuple(round(a + (b - a) * (t - i)) for a, b in zip(DAWN[i], DAWN[i + 1])))
    return small.resize((n, n), Image.BICUBIC).convert("RGBA")


def mark(n: int, radius: float = 0.24, inset: float = 0.0, ground: bool = True) -> Image.Image:
    """``inset``: how much stays free on each side, for icons whose edge the system cuts."""
    k = 4 * n
    im = Image.new("RGBA", (k, k), (0, 0, 0, 0))
    if ground:
        edge = Image.new("L", (k, k), 0)
        ImageDraw.Draw(edge).rounded_rectangle((0, 0, k - 1, k - 1), radius * k, fill=255)
        im.paste(dawn(k), (0, 0), edge)
    d = ImageDraw.Draw(im)
    s = k * (1 - 2 * inset) / 100

    def dot(x, y, r):
        x, y, r = inset * k + x * s, inset * k + y * s, r * s
        d.ellipse((x - r, y - r, x + r, y + r), fill=WHITE)

    def stroke(points, r=4.2):
        for (x0, y0), (x1, y1) in zip(points, points[1:]):
            for i in range(101):
                dot(x0 + (x1 - x0) * i / 100, y0 + (y1 - y0) * i / 100, r)

    # The same numbers as MarkPainter.draw.
    for x, top in ((79, 38), (64.5, 28), (50, 42)):
        stroke([(x, top), (x, 56)])
    stroke([(79, 56), (50, 56)])
    a, b, c, e = (50, 56), (50, 80), (21, 80), (21, 54)
    stroke([tuple((1 - t) ** 3 * a[j] + 3 * (1 - t) ** 2 * t * b[j] + 3 * (1 - t) * t * t * c[j] + t ** 3 * e[j] for j in (0, 1))
            for t in (i / 24 for i in range(25))])
    dot(21, 40.5, 4.6)
    return im.resize((n, n), Image.LANCZOS)


if __name__ == "__main__":
    res = HERE / "android/app/src/main/res"
    for name, n in dict(mdpi=48, hdpi=72, xhdpi=96, xxhdpi=144, xxxhdpi=192).items():
        mark(n).save(res / f"mipmap-{name}/ic_launcher.png")
        mark(n * 9 // 4, inset=0.2, ground=False).save(res / f"mipmap-{name}/ic_launcher_foreground.png")
        dawn(n * 9 // 4).convert("RGB").save(res / f"mipmap-{name}/ic_launcher_background.png")
    (res / "mipmap-anydpi-v26").mkdir(exist_ok=True)
    (res / "mipmap-anydpi-v26/ic_launcher.xml").write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
        '    <background android:drawable="@mipmap/ic_launcher_background"/>\n    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>\n'
        '    <monochrome android:drawable="@mipmap/ic_launcher_foreground"/>\n</adaptive-icon>\n')
    mark(256).save(HERE / "windows/runner/resources/app_icon.ico", sizes=[(n, n) for n in (16, 24, 32, 48, 64, 128, 256)])
    for n in (192, 512):
        mark(n).save(HERE / f"web/icons/Icon-{n}.png")
        mark(n, radius=0, inset=0.1).save(HERE / f"web/icons/Icon-maskable-{n}.png")
    mark(32).save(HERE / "web/favicon.png")
