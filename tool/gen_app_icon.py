"""Ikony aplikace z webu starého Classmate (public/icon-512.png, icon-maskable-512.png).

Windows: windows/runner/resources/app_icon.ico (16–256 px)
Android: android/app/src/main/res/mipmap-*/ic_launcher.png (maskable verze, ať je ikona v kruhu i ve čtverci celá)

Použití: python tool/gen_app_icon.py [cesta ke classmate-selfhost/full]
"""
import sys
from pathlib import Path

from PIL import Image

root = Path(__file__).resolve().parent.parent
web = Path(sys.argv[1]) if len(sys.argv) > 1 else root.parent / "classmate-selfhost" / "full"
public = web / "public"

icon = Image.open(public / "icon-512.png").convert("RGBA")
ico = root / "windows" / "runner" / "resources" / "app_icon.ico"
icon.save(ico, sizes=[(s, s) for s in (16, 20, 24, 32, 40, 48, 64, 128, 256)])
print("windows:", ico)

maskable = Image.open(public / "icon-maskable-512.png").convert("RGBA")
for name, size in {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}.items():
    out = root / "android" / "app" / "src" / "main" / "res" / f"mipmap-{name}" / "ic_launcher.png"
    maskable.resize((size, size), Image.LANCZOS).save(out)
    print("android:", out)

brand = root / "assets" / "brand"
brand.mkdir(parents=True, exist_ok=True)
icon.resize((128, 128), Image.LANCZOS).save(brand / "icon-128.png")
print("aplikace:", brand / "icon-128.png")
