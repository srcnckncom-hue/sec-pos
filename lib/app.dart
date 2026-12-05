import 'package:flutter/material.dart';

import 'core/config/env.dart';
import 'core/platform/desktop.dart';
import 'core/theme/app_spacing.dart';
import 'core/theme/app_theme.dart';
import 'features/auth/auth_gate.dart';

class SecPosApp extends StatelessWidget {
  const SecPosApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SEC ADİSYON',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: ThemeMode.light,
      builder: (context, child) => DesktopShortcuts(child: child ?? const SizedBox.shrink()),
      home: Env.isConfigured ? const AuthGate() : const ConfigMissingScreen(),
    );
  }
}

/// Derlemeye Supabase adresi/anahtarı verilmemişse gösterilir.
class ConfigMissingScreen extends StatelessWidget {
  const ConfigMissingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(
        child: Padding(
          padding: EdgeInsets.all(AppSpacing.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('SEC ADİSYON', style: TextStyle(fontSize: 28)),
              SizedBox(height: AppSpacing.md),
              Text(
                'Ayar eksik: sunucu adresi bu derlemeye eklenmemiş.',
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
