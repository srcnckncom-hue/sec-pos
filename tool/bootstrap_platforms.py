"""flutter create sonrası tek seferlik düzenlemeler.

- Android applicationId ve iOS bundle ID -> com.secpos.app
- Uygulama adı -> SEC POS
- Android yayın imzası: android/key.properties varsa onu kullanır
  (Codemagic oluşturur), yoksa debug imzası.

Beklenen kalıp bulunamazsa hata verip durur; sessizce yanlış dosya üretmez.
"""

import re
import sys
from pathlib import Path

BUNDLE_ID = "com.secpos.app"
APP_NAME = "SEC POS"


def fail(msg: str) -> None:
    sys.exit(f"HATA: {msg}")


def read(path: Path) -> str:
    if not path.exists():
        fail(f"{path} bulunamadı")
    return path.read_text(encoding="utf-8")


def subn_required(pattern, repl, text, path, flags=0, count=0):
    new, n = re.subn(pattern, repl, text, count=count, flags=flags)
    if n == 0:
        fail(f"{path} içinde beklenen kalıp yok: {pattern}")
    print(f"{path}: {n} değişiklik ({pattern})")
    return new


KEYSTORE_BLOCK = """
// Codemagic yayın derlemesinde android/key.properties dosyasını oluşturur.
// Dosya yoksa (yerel deneme) debug imzası kullanılır.
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}
"""

SIGNING_BLOCK = """    signingConfigs {
        create("release") {
            keyAlias = keystoreProperties["keyAlias"] as String?
            keyPassword = keystoreProperties["keyPassword"] as String?
            storeFile = keystoreProperties["storeFile"]?.let { file(it) }
            storePassword = keystoreProperties["storePassword"] as String?
        }
    }

"""


def android() -> None:
    gradle = Path("android/app/build.gradle.kts")
    text = read(gradle)

    text = subn_required(
        r'applicationId\s*=\s*"[^"]+"',
        f'applicationId = "{BUNDLE_ID}"',
        text,
        gradle,
    )

    imports = ""
    for imp in ("import java.io.FileInputStream", "import java.util.Properties"):
        if imp not in text:
            imports += imp + "\n"
    if imports:
        text = imports + "\n" + text

    m = re.search(r"^plugins \{.*?^\}\n", text, flags=re.S | re.M)
    if not m:
        fail(f"{gradle} içinde plugins bloğu yok")
    text = text[: m.end()] + KEYSTORE_BLOCK + text[m.end():]

    text = subn_required(
        r"^[ \t]*buildTypes \{",
        lambda mm: SIGNING_BLOCK + mm.group(0),
        text,
        gradle,
        flags=re.M,
        count=1,
    )
    text = subn_required(
        r'signingConfig = signingConfigs\.getByName\("debug"\)',
        'signingConfig = if (keystorePropertiesFile.exists()) '
        'signingConfigs.getByName("release") '
        'else signingConfigs.getByName("debug")',
        text,
        gradle,
        count=1,
    )
    gradle.write_text(text, encoding="utf-8")

    manifest = Path("android/app/src/main/AndroidManifest.xml")
    text = subn_required(
        r'android:label="[^"]*"',
        f'android:label="{APP_NAME}"',
        read(manifest),
        manifest,
    )
    manifest.write_text(text, encoding="utf-8")


def ios() -> None:
    pbx = Path("ios/Runner.xcodeproj/project.pbxproj")
    text = subn_required(
        r"PRODUCT_BUNDLE_IDENTIFIER = com\.secpos\.[A-Za-z0-9_]+(\.RunnerTests)?;",
        lambda m: f"PRODUCT_BUNDLE_IDENTIFIER = {BUNDLE_ID}{m.group(1) or ''};",
        read(pbx),
        pbx,
    )
    pbx.write_text(text, encoding="utf-8")

    plist = Path("ios/Runner/Info.plist")
    text = subn_required(
        r"(<key>CFBundleDisplayName</key>\s*<string>)[^<]*(</string>)",
        lambda m: f"{m.group(1)}{APP_NAME}{m.group(2)}",
        read(plist),
        plist,
    )
    plist.write_text(text, encoding="utf-8")


if __name__ == "__main__":
    android()
    ios()
    print("Tamam.")
