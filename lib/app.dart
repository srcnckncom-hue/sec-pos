import 'package:flutter/material.dart';

import 'core/theme/app_theme.dart';
import 'features/design_preview/design_preview_screen.dart';

class SecPosApp extends StatelessWidget {
  const SecPosApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SEC POS',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: ThemeMode.light,
      // TODO(adım 2): Giriş (işletme + PIN) ekranı gelince burası değişecek.
      home: const DesignPreviewScreen(),
    );
  }
}
