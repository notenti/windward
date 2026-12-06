# Draw the app icon (macos/AppIcon.iconset) and the site's icon (site/icon.png) from a frame of a real beach.
#
#   tools/icon/run.sh            (renders Lanikai at noon with the app's engine, then runs this)
#   uv run --with pillow tools/icon/make.py <frame.png> <x> <y> <size>
#
# The square (x, y, size), in art pixels, is cut from the frame and scaled up by whole pixels onto Apple's icon grid:
# a rounded square 824 of 1024 across, with a soft shadow beneath it.
import sys
from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter

frame, x, y, size = sys.argv[1], *map(int, sys.argv[2:5])
root = Path(__file__).resolve().parents[2]

art = Image.open(frame).convert("RGB").crop((x, y, x + size, y + size))
CANVAS, BODY, RADIUS = 1024, 824, 185
k = -(-BODY // size)  # whole-number scale, enough to cover the body; the overflow is cropped evenly
big = art.resize((size * k, size * k), Image.NEAREST)
off = (big.width - BODY) // 2
body = big.crop((off, off, off + BODY, off + BODY))

mask = Image.new("L", (BODY, BODY), 0)
ImageDraw.Draw(mask).rounded_rectangle((0, 0, BODY - 1, BODY - 1), RADIUS, fill=255)
at = (CANVAS - BODY) // 2

icon = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
shadow = Image.new("L", (CANVAS, CANVAS), 0)
shadow.paste(mask, (at, at + 12))
shadow = shadow.filter(ImageFilter.GaussianBlur(14)).point(lambda v: v * 0.35)
icon.paste((0, 0, 0, 255), (0, 0), shadow)
icon.paste(body, (at, at), mask)
# a hairline edge so the icon holds its shape on light and dark backgrounds
edge = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
ImageDraw.Draw(edge).rounded_rectangle((at, at, at + BODY - 1, at + BODY - 1), RADIUS, outline=(0, 0, 0, 40), width=2)
icon.alpha_composite(edge)

out = root / "macos/AppIcon.iconset"
for pt in (16, 32, 128, 256, 512):
    for scale in (1, 2):
        px = pt * scale
        name = f"icon_{pt}x{pt}{'@2x' if scale == 2 else ''}.png"
        icon.resize((px, px), Image.LANCZOS).save(out / name, optimize=True)
icon.resize((256, 256), Image.LANCZOS).save(root / "site/icon.png", optimize=True)
print("Drew macos/AppIcon.iconset and site/icon.png")
