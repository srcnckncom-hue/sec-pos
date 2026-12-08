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
s = re.sub(r'window\.Create\(L"[^"]*"', r'window.Create(L"SEC AD\\u0130SYON"', s)
s = re.sub(r"Win32Window::Size size\(\d+, \d+\)", "Win32Window::Size size(1280, 800)", s)
main.write_text(s, encoding="utf-8")

r = rc.read_text(encoding="utf-8")
for key, value in {
    "CompanyName": "SEC ADİSYON",
    "FileDescription": "SEC ADİSYON",
    "ProductName": "SEC ADİSYON",
    "LegalCopyright": "Copyright (C) 2026 SEC ADİSYON",
}.items():
    r = re.sub(rf'VALUE "{key}", "[^"]*"', f'VALUE "{key}", "{value}"', r)
if "code_page(65001)" not in r:
    r = "#pragma code_page(65001)\n" + r
rc.write_text(r, encoding="utf-8")
# --- Pencere ve yazıcı kanalı ("secpos/window"):
#   toggleFullScreen, close      -> tam ekran (program tam ekran açılır)
#   listPrinters                 -> bilgisayarın Windows yazıcıları (EnumPrinters)
#   printRaw {printer,bytes,doc} -> yazıcıya ham veri (ESC/POS) gönderir
# Paket gerektirmez; winspool.lib pragma ile bağlanır.
fw = root / "runner" / "flutter_window.cpp"
c = fw.read_text(encoding="utf-8")
MARK = "// SECPOS_WINDOW_CHANNEL v2"
if "// SECPOS_WINDOW_CHANNEL" in c and MARK not in c:
    sys.exit("flutter_window.cpp has an old SEC POS patch; restore the original file first.")
if MARK not in c:
    helpers = r"""
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <winspool.h>

#include <string>
#include <vector>

#pragma comment(lib, "winspool.lib")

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

std::string SecPosUtf8(const wchar_t* w) {
  if (w == nullptr) return std::string();
  int n = WideCharToMultiByte(CP_UTF8, 0, w, -1, nullptr, 0, nullptr, nullptr);
  if (n <= 1) return std::string();
  std::string s(static_cast<size_t>(n - 1), '\0');
  WideCharToMultiByte(CP_UTF8, 0, w, -1, &s[0], n, nullptr, nullptr);
  return s;
}

std::wstring SecPosWide(const std::string& s) {
  if (s.empty()) return std::wstring();
  int n = MultiByteToWideChar(CP_UTF8, 0, s.c_str(), -1, nullptr, 0);
  if (n <= 1) return std::wstring();
  std::wstring w(static_cast<size_t>(n - 1), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, s.c_str(), -1, &w[0], n);
  return w;
}

flutter::EncodableList SecPosListPrinters() {
  flutter::EncodableList list;
  std::wstring default_name;
  DWORD default_len = 0;
  GetDefaultPrinterW(nullptr, &default_len);
  if (default_len > 0) {
    std::vector<wchar_t> buffer(default_len);
    if (GetDefaultPrinterW(buffer.data(), &default_len)) default_name = buffer.data();
  }
  const DWORD flags = PRINTER_ENUM_LOCAL | PRINTER_ENUM_CONNECTIONS;
  DWORD needed = 0, count = 0;
  EnumPrintersW(flags, nullptr, 2, nullptr, 0, &needed, &count);
  if (needed == 0) return list;
  std::vector<BYTE> data(needed);
  if (!EnumPrintersW(flags, nullptr, 2, data.data(), needed, &needed, &count)) return list;
  auto* info = reinterpret_cast<PRINTER_INFO_2W*>(data.data());
  for (DWORD i = 0; i < count; i++) {
    flutter::EncodableMap m;
    m[flutter::EncodableValue("name")] = flutter::EncodableValue(SecPosUtf8(info[i].pPrinterName));
    m[flutter::EncodableValue("port")] = flutter::EncodableValue(SecPosUtf8(info[i].pPortName));
    m[flutter::EncodableValue("driver")] = flutter::EncodableValue(SecPosUtf8(info[i].pDriverName));
    m[flutter::EncodableValue("isDefault")] = flutter::EncodableValue(
        info[i].pPrinterName != nullptr && default_name == info[i].pPrinterName);
    m[flutter::EncodableValue("offline")] = flutter::EncodableValue(
        (info[i].Status & PRINTER_STATUS_OFFLINE) != 0 ||
        (info[i].Attributes & PRINTER_ATTRIBUTE_WORK_OFFLINE) != 0);
    list.push_back(flutter::EncodableValue(m));
  }
  return list;
}

bool SecPosPrintRaw(const std::string& printer, const std::vector<uint8_t>& bytes,
                    const std::string& doc, std::string* error) {
  std::wstring name = SecPosWide(printer);
  HANDLE handle = nullptr;
  if (!OpenPrinterW(const_cast<LPWSTR>(name.c_str()), &handle, nullptr)) {
    *error = "Yazıcı açılamadı";
    return false;
  }
  std::wstring doc_name = SecPosWide(doc.empty() ? std::string("SEC POS") : doc);
  wchar_t raw_type[] = L"RAW";
  DOC_INFO_1W info = {};
  info.pDocName = const_cast<LPWSTR>(doc_name.c_str());
  info.pOutputFile = nullptr;
  info.pDatatype = raw_type;
  if (StartDocPrinterW(handle, 1, reinterpret_cast<LPBYTE>(&info)) == 0) {
    ClosePrinter(handle);
    *error = "Yazdırma başlatılamadı";
    return false;
  }
  StartPagePrinter(handle);
  DWORD written = 0;
  BOOL ok = WritePrinter(handle, const_cast<uint8_t*>(bytes.data()),
                         static_cast<DWORD>(bytes.size()), &written);
  EndPagePrinter(handle);
  EndDocPrinter(handle);
  ClosePrinter(handle);
  if (!ok || written != bytes.size()) {
    *error = "Yazıcıya gönderilemedi";
    return false;
  }
  return true;
}

const flutter::EncodableValue* SecPosArg(const flutter::EncodableMap& args, const char* key) {
  auto it = args.find(flutter::EncodableValue(key));
  return it == args.end() ? nullptr : &it->second;
}
}  // namespace
"""
    first_ns = c.index("FlutterWindow::FlutterWindow")
    c = c[:first_ns] + helpers + "\n" + c[first_ns:]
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
        const std::string& method = call.method_name();
        if (method == "toggleFullScreen") {
          SecPosSetFullScreen(GetHandle(), !g_full_screen);
          result->Success(flutter::EncodableValue(g_full_screen));
        } else if (method == "close") {
          PostMessage(GetHandle(), WM_CLOSE, 0, 0);
          result->Success();
        } else if (method == "listPrinters") {
          result->Success(flutter::EncodableValue(SecPosListPrinters()));
        } else if (method == "printRaw") {
          const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
          const flutter::EncodableValue* printer = args ? SecPosArg(*args, "printer") : nullptr;
          const flutter::EncodableValue* bytes = args ? SecPosArg(*args, "bytes") : nullptr;
          const flutter::EncodableValue* doc = args ? SecPosArg(*args, "doc") : nullptr;
          const auto* printer_name = printer ? std::get_if<std::string>(printer) : nullptr;
          const auto* data = bytes ? std::get_if<std::vector<uint8_t>>(bytes) : nullptr;
          const auto* doc_name = doc ? std::get_if<std::string>(doc) : nullptr;
          if (printer_name == nullptr || data == nullptr) {
            result->Error("bad_args", "printer ve bytes gerekli");
            return;
          }
          std::string error;
          if (SecPosPrintRaw(*printer_name, *data, doc_name ? *doc_name : std::string(), &error)) {
            result->Success();
          } else {
            result->Error("print_failed", error);
          }
        } else {
          result->NotImplemented();
        }
      });"""
    c = c.replace(reg, channel, 1)
    show = "this->Show();"
    if show not in c:
        sys.exit("flutter_window.cpp: this->Show() not found")
    c = c.replace(show, "this->Show();\n    SecPosSetFullScreen(GetHandle(), true);", 1)
    c = c.replace("  if (flutter_controller_) {\n    flutter_controller_ = nullptr;",
                  "  g_window_channel = nullptr;\n  if (flutter_controller_) {\n    flutter_controller_ = nullptr;", 1)
    fw.write_text(c, encoding="utf-8")

# --- Uyarı sesi: aynı kanala "playSound" {bytes: WAV} eklenir (winmm PlaySound).
# Ayrı işaretle eklenir; v2 kanalı olan dosyaya da sonradan uygulanır.
c = fw.read_text(encoding="utf-8")
SOUND = "// SECPOS_SOUND v1"
if SOUND not in c:
    sound_helpers = r"""
#include <mmsystem.h>
#pragma comment(lib, "winmm.lib")

""" + SOUND + r"""
namespace {
std::vector<uint8_t> g_sound_bytes;

void SecPosPlaySound(const std::vector<uint8_t>& wav) {
  PlaySoundW(nullptr, nullptr, 0);
  g_sound_bytes = wav;
  if (g_sound_bytes.empty()) return;
  PlaySoundW(reinterpret_cast<LPCWSTR>(g_sound_bytes.data()), nullptr,
             SND_MEMORY | SND_ASYNC | SND_NODEFAULT);
}
}  // namespace
"""
    first_ns = c.index("FlutterWindow::FlutterWindow")
    c = c[:first_ns] + sound_helpers + "\n" + c[first_ns:]
    tail = "        } else {\n          result->NotImplemented();"
    if tail not in c:
        sys.exit("flutter_window.cpp: method channel else-branch not found")
    branch = r"""        } else if (method == "playSound") {
          const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
          const flutter::EncodableValue* bytes = args ? SecPosArg(*args, "bytes") : nullptr;
          const auto* data = bytes ? std::get_if<std::vector<uint8_t>>(bytes) : nullptr;
          if (data == nullptr) {
            result->Error("bad_args", "bytes gerekli");
            return;
          }
          SecPosPlaySound(*data);
          result->Success();
""" + tail
    c = c.replace(tail, branch, 1)
    fw.write_text(c, encoding="utf-8")

print("windows: SEC POS ayarlari yapildi")
