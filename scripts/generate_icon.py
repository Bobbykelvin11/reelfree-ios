#!/usr/bin/env python3
"""ReelFree app icon (original): coral-to-magenta gradient, white film strip with a bold play button."""
import os
from PIL import Image, ImageDraw, ImageFilter

S = 2048
OUT = os.path.join(os.path.dirname(__file__), "..", "ReelFree", "Assets.xcassets", "AppIcon.appiconset", "AppIcon-1024.png")

top, bot = (255, 112, 64), (196, 28, 98)
big = Image.linear_gradient("L").resize((S * 2, S * 2)).rotate(40, resample=Image.BICUBIC)
grad = big.crop((S // 2, S // 2, S // 2 + S, S // 2 + S))
img = Image.composite(Image.new("RGB", (S, S), bot), Image.new("RGB", (S, S), top), grad).convert("RGBA")

glow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
ImageDraw.Draw(glow).ellipse([S * .0, S * -.1, S * .8, S * .5], fill=(255, 200, 150, 120))
img = Image.alpha_composite(img, glow.filter(ImageFilter.GaussianBlur(220)))

# film strip card with soft shadow
card = [S * .17, S * .27, S * .83, S * .73]
shadow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
ImageDraw.Draw(shadow).rounded_rectangle([card[0], card[1] + S * .03, card[2], card[3] + S * .03], int(S * .07), fill=(60, 0, 40, 130))
img = Image.alpha_composite(img, shadow.filter(ImageFilter.GaussianBlur(60)))
d = ImageDraw.Draw(img)
d.rounded_rectangle(card, int(S * .07), fill=(255, 255, 255, 255))

# film perforations on both long edges
hole = (225, 70, 85, 255)
n = 7
for i in range(n):
    x = card[0] + S * .055 + i * (card[2] - card[0] - S * .11 - S * .045) / (n - 1)
    for y in (card[1] + S * .03, card[3] - S * .03 - S * .045):
        d.rounded_rectangle([x, y, x + S * .045, y + S * .045], int(S * .012), fill=hole)

# play triangle
cx, cy = S * .5, S * .5
r = S * .115
d.polygon([(cx - r * .7, cy - r), (cx - r * .7, cy + r), (cx + r * 1.1, cy)], fill=(214, 40, 90, 255))
img = img.convert("RGB").resize((1024, 1024), Image.LANCZOS)
os.makedirs(os.path.dirname(OUT), exist_ok=True)
img.save(OUT, "PNG")
print("wrote", OUT)
