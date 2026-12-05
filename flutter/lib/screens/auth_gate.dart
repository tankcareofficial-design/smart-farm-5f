import 'package:flutter/material.dart';

import '../services/auth_scope.dart';
import '../stores/settings_store.dart';
import 'home_screen.dart';
import 'main_screen.dart';
import 'welcome_screen.dart';

/// บังคับเข้าสู่ระบบก่อนใช้งาน (แบบแอปกล้อง)
///  - ยังไม่เข้าสู่ระบบ -> หน้าเข้าสู่ระบบ/สมัครใช้งาน
///  - เข้าสู่ระบบแล้ว -> ฟาร์มของฉัน
///  - แอปที่ build โดยไม่มีการตั้งค่า Firebase (รุ่นทดลอง) -> หน้าควบคุมเดิม
/// Firebase จำการเข้าสู่ระบบไว้ในเครื่อง ครั้งต่อไปไม่ต้องกรอกใหม่ และเปิดได้แม้ไม่มีเน็ต
class AuthGate extends StatelessWidget {
  const AuthGate({super.key, required this.settingsStore, this.home});

  final SettingsStore settingsStore;

  /// inject ในเทสต์
  final Widget? home;

  @override
  Widget build(BuildContext context) {
    final auth = AuthScope.of(context);
    return ListenableBuilder(
      listenable: auth,
      builder: (context, _) {
        final Widget page;
        final String key;
        if (!auth.available) {
          page = MainScreen(settingsStore: settingsStore);
          key = 'local';
        } else if (auth.user == null) {
          page = const WelcomeScreen();
          key = 'welcome';
          // ออกจากระบบจากหน้าที่ซ้อนอยู่ -> ปิดหน้าเหล่านั้นกลับมาที่หน้าเข้าสู่ระบบ
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!context.mounted) return;
            final nav = Navigator.maybeOf(context);
            if (nav != null && nav.canPop()) nav.popUntil((r) => r.isFirst);
          });
        } else {
          page = home ?? HomeScreen(settingsStore: settingsStore);
          key = 'home:${auth.user!.uid}';
        }
        return AnimatedSwitcher(
          duration: const Duration(milliseconds: 400),
          child: KeyedSubtree(key: ValueKey(key), child: page),
        );
      },
    );
  }
}
