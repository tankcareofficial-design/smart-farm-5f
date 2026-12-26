import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'alerts/alert_background.dart';
import 'alerts/alert_service.dart';
import 'alerts/phone_notifier.dart';
import 'core/localization/app_localizations.dart';
import 'core/theme/sf_theme.dart';
import 'models/app_settings.dart';
import 'screens/splash_screen.dart';
import 'services/auth_scope.dart';
import 'services/auth_service.dart';
import 'services/firebase_auth_service.dart';
import 'services/firebase_cloud_farm_service.dart';
import 'stores/settings_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final settingsStore = SettingsStore();
  await settingsStore.initialize();

  // บัญชีเป็นทางเลือก: ถ้าไม่มี google-services.json / ไม่มีเน็ต init จะล้มแบบเงียบ
  // และแอปทำงานโหมด Local ตามปกติ (available = false)
  final AuthService auth = FirebaseAuthService();
  await auth.init();

  if (auth.available) {
    // เตือนทันทีระหว่างเปิดแอป + งานเบื้องหลังตอนปิดแอป
    AlertService(
      auth: auth,
      cloud: FirebaseCloudFarmService(),
      notifier: LocalPhoneNotifier(),
    ).start();
    unawaited(registerAlertBackground());
  }

  runApp(SmartFarmApp(settingsStore: settingsStore, auth: auth));
}

class SmartFarmApp extends StatelessWidget {
  const SmartFarmApp({super.key, required this.settingsStore, this.auth});

  final SettingsStore settingsStore;
  final AuthService? auth;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: settingsStore,
      builder: (context, _) {
        final settings = settingsStore.settings;

        final app = MaterialApp(
          debugShowCheckedModeBanner: false,
          title: 'Smartfarm+',
          theme: SFTheme.light,
          darkTheme: SFTheme.dark,
          themeMode: switch (settings.themeMode) {
            AppThemeMode.system => ThemeMode.system,
            AppThemeMode.light => ThemeMode.light,
            AppThemeMode.dark => ThemeMode.dark,
          },
          locale: Locale(settings.languageCode),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: SplashScreen(settingsStore: settingsStore),
        );
        return AuthScope(auth: auth ?? NoAuthService(), child: app);
      },
    );
  }
}
