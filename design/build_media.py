"""Build the textures in src/Media from design/assets.html.

The page draws each texture with the CSS the mockup uses. This photographs it
with headless Chrome at twice its size on a transparent background, cuts the
pictures apart and writes them as uncompressed 32-bit TGA, which every game
client reads.

    python design/build_media.py

Needs Chrome (or Edge) and Pillow. The result depends on the browser's
rasteriser, so the TGAs are committed rather than rebuilt in CI.
"""

import pathlib
import shutil
import subprocess
import sys
import tempfile

from PIL import Image

HERE = pathlib.Path(__file__).resolve().parent
OUT = HERE.parent / "src" / "Media"
SCALE = 2  # texture pixels per unit in the game

BROWSERS = [
    r"C:\Program Files\Google\Chrome\Application\chrome.exe",
    r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
    "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
]

# The paper: a 372 x 464 leaf with 24 units of shadow room all round.
PAPER_MARGIN = 24
PAPER_HEIGHT = 464
PAPER_CAP = 30  # units of the leaf kept whole at the top and the bottom

# name -> (x, y, width, height) on the sheet in units, and the colour to force
# under the alpha. A single-colour mark is forced to that colour everywhere, so
# the see-through pixels round its edge do not drag it towards black when the
# game filters the texture.
SHEET = {
    "Seal": ((0, 0, 64, 64), None),
    "Ring": ((64, 0, 64, 64), (140, 31, 23)),
    "Blot": ((128, 0, 32, 32), (46, 33, 20)),
    "Dot": ((160, 0, 16, 16), (255, 255, 255)),
    "Sweep": ((0, 64, 256, 32), (255, 247, 215)),
    "Shine": ((0, 96, 256, 32), (255, 248, 215)),
    "Band": ((0, 128, 256, 8), (255, 255, 255)),
}


def browser():
    for candidate in BROWSERS:
        if pathlib.Path(candidate).exists():
            return candidate
    found = shutil.which("chrome") or shutil.which("chromium") or shutil.which("google-chrome")
    if not found:
        sys.exit("No Chrome or Edge found to draw the textures with.")
    return found


def photograph(exe, name, folder):
    png = folder / f"{name}.png"
    subprocess.run(
        [
            exe, "--headless=new", "--disable-gpu", "--hide-scrollbars",
            f"--user-data-dir={folder / 'profile'}",
            f"--screenshot={png}",
            "--window-size=512,512",
            f"--force-device-scale-factor={SCALE}",
            "--default-background-color=00000000",
            (HERE / "assets.html").as_uri() + f"?a={name}",
        ],
        check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
    )
    image = Image.open(png).convert("RGBA")
    if image.size != (512 * SCALE, 512 * SCALE):
        sys.exit(f"{name}: expected a {512 * SCALE}px square, got {image.size}")
    if image.getextrema()[3][0] == 255:
        sys.exit(f"{name}: the picture has no transparency; the browser ignored the clear background")
    return image


def save(image, name):
    OUT.mkdir(parents=True, exist_ok=True)
    path = OUT / f"{name}.tga"
    image.save(path, format="TGA")
    print(f"  {name}.tga  {image.width}x{image.height}")


def tint(image, colour):
    solid = Image.new("RGBA", image.size, colour + (0,))
    solid.putalpha(image.getchannel("A"))
    return solid


def paper_foot(paper):
    """The bottom of the leaf as its own strip, with a soft top edge.

    The game draws the middle of the leaf as a crop of the tall picture, so the
    bottom cap never lines up with the grain above it. The strip therefore
    starts one cap higher than it needs to and fades in over that distance,
    covering the join. Only the paper fades: the edge and its shadow stay with
    the middle piece there, or they would be drawn twice.
    """
    cap = PAPER_CAP * SCALE
    top = (PAPER_MARGIN + PAPER_HEIGHT - PAPER_CAP * 2) * SCALE
    strip = paper.crop((0, top, paper.width, paper.height))
    pixels = strip.load()
    for y in range(cap):
        ramp = (y + 0.5) / cap
        for x in range(strip.width):
            r, g, b, a = pixels[x, y]
            pixels[x, y] = (r, g, b, round(a * ramp) if a >= 250 else 0)
    foot = Image.new("RGBA", (paper.width, 256), (0, 0, 0, 0))
    foot.paste(strip, (0, 0))
    return foot


def dotted_rule():
    """One dot and one gap; the game repeats it along a row."""
    image = Image.new("RGBA", (4, 4), (255, 255, 255, 0))
    for y in range(4):
        for x in range(2):
            image.putpixel((x, y), (255, 255, 255, 255))
    return image


def main():
    exe = browser()
    with tempfile.TemporaryDirectory() as tmp:
        folder = pathlib.Path(tmp)
        paper = photograph(exe, "paper", folder)
        sheet = photograph(exe, "sheet", folder)

    print(f"Writing {OUT}")
    save(paper, "Paper")
    save(paper_foot(paper), "PaperFoot")
    for name, ((x, y, w, h), colour) in SHEET.items():
        piece = sheet.crop((x * SCALE, y * SCALE, (x + w) * SCALE, (y + h) * SCALE))
        save(tint(piece, colour) if colour else piece, name)
    save(dotted_rule(), "Dots")


if __name__ == "__main__":
    main()
