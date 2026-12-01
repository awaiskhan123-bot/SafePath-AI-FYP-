import 'package:flutter/material.dart';

import 'core/theme/app_theme.dart';
import 'core/theme/theme_controller.dart';
import 'screens/splash_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await ThemeController.load(); // restore saved theme, contrast and text size
  runApp(const AssistiveNavigationApp());
}

class AssistiveNavigationApp extends StatelessWidget {
  const AssistiveNavigationApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: ThemeController.listenable,
      builder: (context, _) {
        final highContrast = ThemeController.highContrast.value;

        return MaterialApp(
          title: 'SafePath AI',
          debugShowCheckedModeBanner: false,
          theme: highContrast ? AppTheme.highContrast : AppTheme.light,
          darkTheme: highContrast ? AppTheme.highContrast : AppTheme.dark,
          themeMode: ThemeController.mode.value,
          builder: _applyTextScale,
          home: const SplashScreen(),
        );
      },
    );
  }

  /// Applies the in-app text size on top of the phone's own font setting.
  static Widget _applyTextScale(BuildContext context, Widget? child) {
    final mq = MediaQuery.of(context);
    final systemScale = mq.textScaler.scale(14) / 14;

    return MediaQuery(
      data: mq.copyWith(
        textScaler: TextScaler.linear(
          systemScale * ThemeController.textScale.value,
        ),
      ),
      child: child!,
    );
  }
}