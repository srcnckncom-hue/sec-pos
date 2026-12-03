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
