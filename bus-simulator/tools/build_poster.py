"""Route map poster for the bus stops: python build_poster.py <map.png> <font.ttf> <tex dir>"""
import sys; from PIL import Image, ImageDraw, ImageFont
MAP, FONT, OUT = sys.argv[1:4]; W, H = 512, 832; im = Image.new("RGB", (W, H), (236, 232, 222)); d = ImageDraw.Draw(im); f = lambda s: ImageFont.truetype(FONT, s)
d.rectangle([0, 0, W, 118], fill=(24, 52, 96)); d.text((28, 14), "CITY BUS", font=f(62), fill=(244, 240, 230)); d.text((30, 74), "ROUTE MAP", font=f(32), fill=(238, 176, 60))
m = Image.open(MAP).convert("RGB").resize((460, 460), Image.LANCZOS); im.paste(m, (26, 142)); d.rectangle([26, 142, 486, 602], outline=(60, 60, 60), width=3)
for i, (n, t, c) in enumerate((("1", "Terminal - Sea Beach", (184, 40, 30)), ("2", "West Gate - Dhaba", (30, 104, 60)), ("7", "Harbour - Alpine Village", (28, 74, 140)))):
    y = 626 + i * 62; d.rounded_rectangle([28, y, 80, y + 46], 8, fill=c); d.text((54, y + 23), n, font=f(36), fill="white", anchor="mm"); d.text((98, y + 23), t, font=f(33), fill=(40, 40, 44), anchor="lm")
im.save(OUT + "/poster.png")

# Signs of the fuel station: canopy, price board, workshop.
from PIL import ImageDraw, ImageFont
im = Image.new("RGB", (1024, 512), (238, 236, 228)); d = ImageDraw.Draw(im); f = lambda n: ImageFont.truetype(sys.argv[2], n)
d.rectangle([0, 0, 1023, 127], fill=(176, 24, 20)); d.text((512, 66), "KALINGA FUELS", font=f(112), fill=(250, 246, 236), anchor="mm")
d.rectangle([0, 128, 511, 383], fill=(18, 40, 84)); d.text((256, 180), "DIESEL", font=f(76), fill=(255, 255, 255), anchor="mm"); d.text((256, 268), "₹ 10", font=f(120), fill=(255, 190, 40), anchor="mm"); d.text((256, 350), "OIL  AIR  WATER", font=f(44), fill=(255, 255, 255), anchor="mm")
d.rectangle([0, 384, 1023, 511], fill=(240, 184, 30)); d.text((512, 450), "BUS WORKSHOP  -  OIL  TYRE  BRAKE", font=f(66), fill=(24, 22, 20), anchor="mm")
im.save(OUT + "/pump_sign.png")
