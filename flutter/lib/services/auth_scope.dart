import 'package:flutter/widgets.dart';

import 'auth_service.dart';

/// ส่ง [AuthService] ลงไปให้ทุกหน้าโดยไม่ต้องไล่ส่ง parameter
class AuthScope extends InheritedNotifier<AuthService> {
  const AuthScope({super.key, required AuthService auth, required super.child})
    : super(notifier: auth);

  static AuthService of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AuthScope>();
    return scope?.notifier ?? _fallback;
  }

  static final AuthService _fallback = NoAuthService();
}
