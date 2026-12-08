import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Masaüstü (Windows) programı mı?
bool get isDesktop =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.linux);

/// Windows pencere kanalı (windows/runner/flutter_window.cpp; tool/patch_windows.py
/// ekler). Program tam ekran açılır; F11 ve menüden aç/kapa, "Programı kapat".
const _channel = MethodChannel('secpos/window');

Future<void> toggleFullScreen() async {
  if (!isDesktop) return;
  try {
    await _channel.invokeMethod<bool>('toggleFullScreen');
  } on MissingPluginException {
    // Eski derleme: kanal yok.
  }
}

Future<void> closeProgram() async {
  if (!isDesktop) return;
  try {
    await _channel.invokeMethod<void>('close');
  } on MissingPluginException {
    await SystemNavigator.pop();
  }
}

/// F11 kısayolu (tüm ekranlarda).
class DesktopShortcuts extends StatelessWidget {
  const DesktopShortcuts({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!isDesktop) return child;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.f11): toggleFullScreen,
      },
      child: Focus(autofocus: true, child: child),
    );
  }
}

// ---------------------------------------------------------------- uyarı sesi

Uint8List? _alertBytes;

/// Uyarı sesi (assets/sounds/alert.wav). Yalnız Windows programında çalar;
/// eski derlemede ya da ses çalınamazsa sessiz geçer.
Future<void> playAlertSound() async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.windows) return;
  try {
    _alertBytes ??= (await rootBundle.load('assets/sounds/alert.wav')).buffer.asUint8List();
    await _channel.invokeMethod<void>('playSound', {'bytes': _alertBytes});
  } on MissingPluginException {
    // Eski derleme: ses kanalı yok.
  } on PlatformException {
    // Ses aygıtı yok ya da meşgul.
  } on FlutterError {
    // Ses dosyası pakette yok.
  }
}

// ---------------------------------------------------------------- yazıcılar

/// Bilgisayara kurulu (Windows) yazıcı.
class SystemPrinter {
  const SystemPrinter({
    required this.name,
    required this.port,
    required this.driver,
    required this.isDefault,
    required this.offline,
  });

  factory SystemPrinter.fromMap(Map<Object?, Object?> m) => SystemPrinter(
        name: '${m['name'] ?? ''}',
        port: '${m['port'] ?? ''}',
        driver: '${m['driver'] ?? ''}',
        isDefault: m['isDefault'] == true,
        offline: m['offline'] == true,
      );

  final String name;
  final String port;
  final String driver;
  final bool isDefault;
  final bool offline;
}

/// Windows yazıcılarını okuyabilen program mı (yalnız Windows masaüstü).
bool get canUseSystemPrinters => !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

/// Bu bilgisayarın yazıcıları (varsayılan önce). Eski derlemede boş liste.
Future<List<SystemPrinter>> listSystemPrinters() async {
  if (!canUseSystemPrinters) return const [];
  try {
    final raw = await _channel.invokeMethod<List<Object?>>('listPrinters') ?? const [];
    final list = raw.whereType<Map<Object?, Object?>>().map(SystemPrinter.fromMap).toList()
      ..sort((a, b) {
        if (a.isDefault != b.isDefault) return a.isDefault ? -1 : 1;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    return list;
  } on MissingPluginException {
    return const [];
  }
}

/// Windows yazıcısına ham veri (ESC/POS) gönderir. Hata olursa açıklamalı
/// [PlatformException] fırlatır.
Future<void> printRawToSystemPrinter(String printer, Uint8List bytes, {String doc = 'SEC ADİSYON'}) async {
  if (!canUseSystemPrinters) {
    throw PlatformException(code: 'unsupported', message: 'Bu cihazda bilgisayar yazıcısı kullanılamaz');
  }
  await _channel.invokeMethod<void>('printRaw', {'printer': printer, 'bytes': bytes, 'doc': doc});
}
