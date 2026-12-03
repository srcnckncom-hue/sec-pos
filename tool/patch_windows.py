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
    sys.exit("windows/runner not found; run flutter create --platforms windows first.")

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
# --- Tam ekran: program tam ekran açılır; Dart tarafı "secpos/window" kanalıyla
# F11 (toggleFullScreen) ve "Programı kapat" (close) çağırır. Paket gerektirmez.
fw = root / "runner" / "flutter_window.cpp"
c = fw.read_text(encoding="utf-8")
MARK = "// SECPOS_WINDOW_CHANNEL"
if MARK not in c:
    helpers = r"""
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

""" + MARK + r"""
namespace {
std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> g_window_channel;
bool g_full_screen = false;
LONG g_saved_style = 0;
WINDOWPLACEMENT g_saved_placement = {sizeof(WINDOWPLACEMENT)};

void SecPosSetFullScreen(HWND hwnd, bool full) {
  if (hwnd == nullptr || full == g_full_screen) return;
  if (full) {
    g_saved_style = GetWindowLong(hwnd, GWL_STYLE);
    GetWindowPlacement(hwnd, &g_saved_placement);
    MONITORINFO mi = {sizeof(mi)};
    GetMonitorInfo(MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST), &mi);
    SetWindowLong(hwnd, GWL_STYLE, g_saved_style & ~WS_OVERLAPPEDWINDOW);
    SetWindowPos(hwnd, HWND_TOP, mi.rcMonitor.left, mi.rcMonitor.top,
                 mi.rcMonitor.right - mi.rcMonitor.left,
                 mi.rcMonitor.bottom - mi.rcMonitor.top,
                 SWP_NOOWNERZORDER | SWP_FRAMECHANGED);
  } else {
    SetWindowLong(hwnd, GWL_STYLE, g_saved_style);
    SetWindowPlacement(hwnd, &g_saved_placement);
    SetWindowPos(hwnd, nullptr, 0, 0, 0, 0,
                 SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOOWNERZORDER |
                     SWP_FRAMECHANGED);
  }
  g_full_screen = full;
}
}  // namespace
"""
    # include satırlarından sonra yardımcılar
    first_ns = c.index("FlutterWindow::FlutterWindow")
    c = c[:first_ns] + helpers + "\n" + c[first_ns:]
    # kanal: eklentiler kaydedildikten sonra
    reg = "RegisterPlugins(flutter_controller_->engine());"
    if reg not in c:
        sys.exit("flutter_window.cpp: RegisterPlugins line not found")
    channel = reg + r"""
  g_window_channel = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "secpos/window",
      &flutter::StandardMethodCodec::GetInstance());
  g_window_channel->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
        if (call.method_name() == "toggleFullScreen") {
          SecPosSetFullScreen(GetHandle(), !g_full_screen);
          result->Success(flutter::EncodableValue(g_full_screen));
        } else if (call.method_name() == "close") {
          PostMessage(GetHandle(), WM_CLOSE, 0, 0);
          result->Success();
        } else {
          result->NotImplemented();
        }
      });"""
    c = c.replace(reg, channel, 1)
    # ilk kare çizilip pencere gösterilince tam ekrana geç
    show = "this->Show();"
    if show not in c:
        sys.exit("flutter_window.cpp: this->Show() not found")
    c = c.replace(show, "this->Show();\n    SecPosSetFullScreen(GetHandle(), true);", 1)
    # kapanışta kanal motordan önce bırakılsın
    c = c.replace("  if (flutter_controller_) {\n    flutter_controller_ = nullptr;",
                  "  g_window_channel = nullptr;\n  if (flutter_controller_) {\n    flutter_controller_ = nullptr;", 1)
    fw.write_text(c, encoding="utf-8")

print("windows: SEC POS ayarlari yapildi")
