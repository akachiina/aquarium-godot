"""Prepare export icons from the original artwork without changing its rights."""
import argparse
from pathlib import Path
from PIL import Image

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="Original ICO or independently verified matching PNG")
    parser.add_argument("out", type=Path, help="Empty private directory outside the checkout")
    args = parser.parse_args()
    if args.out.resolve().is_relative_to(Path(__file__).resolve().parents[1]):
        parser.error("private icons must be outside the checkout")
    args.out.mkdir(mode=0o700, parents=True, exist_ok=True)
    if any(args.out.iterdir()):
        parser.error("output must be empty")
    with Image.open(args.source) as source:
        if source.format == "ICO":
            # Keep hand-tuned small frames and AND masks in the Windows resource.
            (args.out / "Aquarium.ico").write_bytes(args.source.read_bytes())
        elif source.format != "PNG":
            parser.error("expected an ICO or PNG")
        image = source.convert("RGBA")
    if image.width != image.height:
        parser.error("expected square source, will not crop or stretch")
    image.save(args.out / "icon.png")
    # On the 108dp Android canvas keep the face, mascot's head and wordmark
    # inside the 66dp safe circle; the decorative corners may be masked.
    # Optical centering favors the wordmark at the lower left of the artwork.
    fore = Image.new("RGBA", (432, 432))
    fore.alpha_composite(image.resize((248, 248), Image.Resampling.LANCZOS), (98, 84))
    fore.save(args.out / "foreground.png")
    # Extend the original pink frame rather than adding a white letterbox.
    edge = image.getpixel((image.width // 2, 0))
    Image.new("RGB", (432, 432), edge[:3]).save(args.out / "background.png")

if __name__ == "__main__":
    main()
