"""Draws the mark of the program (`Mark` in lib/ui/kit.dart) in every size Android, Windows and the web ask for.

    python tool/icon.py     # needs Pillow
"""
from pathlib import Path

from PIL import Image, ImageDraw

HERE = Path(__file__).resolve().parents[1]
BOARD, MARIGOLD, CHALK = (0x12, 0x40, 0x2F), (0xFF, 0xC0, 0x2E), (0xF3, 0xFB, 0xF5)


def mark(n: int, radius: float = 0.22, inset: float = 0.0, ground: bool = True) -> Image.Image:
    """``inset``: how much stays free on each side, for icons whose edge the system cuts."""
    k = 4 * n
    im = Image.new("RGBA", (k, k), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    if ground:
        d.rounded_rectangle((0, 0, k - 1, k - 1), radius * k, fill=BOARD)
    s = k * (1 - 2 * inset)

    def stroke(a, b, wide, color):
        (x0, y0), (x1, y1), r = [(inset * k + x * s, inset * k + y * s) for x, y in (a, b)] + [wide * s / 2]
        d.line((x0, y0, x1, y1), fill=color, width=round(2 * r))
        for x, y in ((x0, y0), (x1, y1)):
            d.ellipse((x - r, y - r, x + r, y + r), fill=color)

    for i, tall in enumerate((0.14, 0.34, 0.5, 0.26, 0.4, 0.16)):
        x = 0.2 + 0.12 * i
        stroke((x, 0.43 - tall / 2), (x, 0.43 + tall / 2), 0.085, MARIGOLD)
    stroke((0.18, 0.82), (0.82, 0.82), 0.055, CHALK)
    return im.resize((n, n), Image.LANCZOS)


if __name__ == "__main__":
    res = HERE / "android/app/src/main/res"
    for name, n in dict(mdpi=48, hdpi=72, xhdpi=96, xxhdpi=144, xxxhdpi=192).items():
        mark(n).save(res / f"mipmap-{name}/ic_launcher.png")
        mark(n * 9 // 4, inset=0.24, ground=False).save(res / f"mipmap-{name}/ic_launcher_foreground.png")
    (res / "mipmap-anydpi-v26").mkdir(exist_ok=True)
    (res / "mipmap-anydpi-v26/ic_launcher.xml").write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
        '    <background android:drawable="@color/board"/>\n    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>\n</adaptive-icon>\n')
    (res / "values/colors.xml").write_text('<?xml version="1.0" encoding="utf-8"?>\n<resources>\n    <color name="board">#12402F</color>\n</resources>\n')
    mark(256).save(HERE / "windows/runner/resources/app_icon.ico", sizes=[(n, n) for n in (16, 24, 32, 48, 64, 128, 256)])
    for n in (192, 512):
        mark(n).save(HERE / f"web/icons/Icon-{n}.png")
        mark(n, radius=0, inset=0.12).save(HERE / f"web/icons/Icon-maskable-{n}.png")
    mark(32).save(HERE / "web/favicon.png")
