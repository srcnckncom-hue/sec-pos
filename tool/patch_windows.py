"""windows/ klasörünü SEC POS için ayarlar: pencere başlığı, boyutu, ürün adı.

Hem ilk oluşturmada hem sonraki derlemelerde güvenle tekrar çalışır.
"""
import pathlib
import re
import sys

root = pathlib.Path(__file__).resolve().parent.parent / "windows"
main = root / "runner" / "main.cpp"
rc = root / "runner" / "Runner.rc"
if not main.exists() or not rc.exists():
    sys.exit("windows/runner bulunamadı; önce flutter create --platforms windows çalışmalı.")

s = main.read_text(encoding="utf-8")
s = re.sub(r'window\.Create\(L"[^"]*"', 'window.Create(L"SEC POS"', s)
s = re.sub(r"Win32Window::Size size\(\d+, \d+\)", "Win32Window::Size size(1280, 800)", s)
main.write_text(s, encoding="utf-8")

r = rc.read_text(encoding="utf-8")
for key, value in {
    "CompanyName": "SEC POS",
    "FileDescription": "SEC POS",
    "ProductName": "SEC POS",
    "LegalCopyright": "Copyright (C) 2026 SEC POS",
}.items():
    r = re.sub(rf'VALUE "{key}", "[^"]*"', f'VALUE "{key}", "{value}"', r)
rc.write_text(r, encoding="utf-8")
print("windows/ SEC POS olarak ayarlandı")
