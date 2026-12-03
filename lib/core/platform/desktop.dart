import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';

/// Masaüstü (Windows) programı mı?
bool get isDesktop =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.linux);

/// Masaüstünde pencereyi hazırlar: program tam ekran açılır.
/// F11 tam ekrana girip çıkar; menüde "Programı kapat" vardır.
Future<void> initDesktopWindow() async {
  if (!isDesktop) return;
  await windowManager.ensureInitialized();
  const options = WindowOptions(
    title: 'SEC POS',
    minimumSize: Size(1024, 680),
    center: true,
  );
  await windowManager.waitUntilReadyToShow(options, () async {
    await windowManager.show();
    await windowManager.focus();
    await windowManager.setFullScreen(true);
  });
}

Future<void> toggleFullScreen() async {
  if (!isDesktop) return;
  final full = await windowManager.isFullScreen();
  await windowManager.setFullScreen(!full);
}

Future<void> closeProgram() async {
  if (!isDesktop) return;
  await windowManager.close();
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
