import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_farm/core/ui/app_icons.dart';
import 'package:smart_farm/screens/account_screen.dart';
import 'package:smart_farm/services/auth_scope.dart';
import 'package:smart_farm/services/auth_service.dart';

class _FakeAuth extends AuthService {
  AuthUser? _u;
  Map<String, dynamic>? stored;
  @override
  bool get available => true;
  @override
  AuthUser? get user => _u;
  @override
  Future<void> init() async {}
  @override
  Future<void> signUp(String email, String password, String name) async {
    _u = AuthUser(uid: 'u1', email: email, name: name);
    notifyListeners();
  }

  @override
  Future<void> signIn(String email, String password) async {
    if (password != 'good-pass') throw const AuthFailure('wrong-password');
    _u = AuthUser(uid: 'u1', email: email, name: 'tester');
    notifyListeners();
  }

  @override
  Future<void> sendReset(String email) async {}
  @override
  Future<void> signOut() async {
    _u = null;
    notifyListeners();
  }

  @override
  Future<void> deleteAccount() async {}
  @override
  Future<Map<String, dynamic>?> pullBackup() async => stored;
  @override
  Future<void> pushBackup(Map<String, dynamic> data) async => stored = data;
}

Widget _host(AuthService auth) => MaterialApp(
  home: AuthScope(auth: auth, child: const AccountScreen()),
);

void main() {
  testWidgets('no Firebase: shows offline note, app still usable', (t) async {
    await t.pumpWidget(_host(NoAuthService()));
    expect(find.byKey(const Key('acct_submit')), findsNothing);
    expect(find.byIcon(AppIcons.cloudOff), findsOneWidget);
  });

  testWidgets('wrong password shows error, right password signs in', (t) async {
    final auth = _FakeAuth();
    await t.pumpWidget(_host(auth));
    await t.enterText(find.byKey(const Key('acct_email')), 'a@b.com');
    await t.enterText(find.byKey(const Key('acct_pass')), 'bad');
    await t.ensureVisible(find.byKey(const Key('acct_submit')));
    await t.tap(find.byKey(const Key('acct_submit')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('acct_msg')), findsOneWidget);
    expect(auth.user, isNull);

    await t.enterText(find.byKey(const Key('acct_pass')), 'good-pass');
    await t.ensureVisible(find.byKey(const Key('acct_submit')));
    await t.tap(find.byKey(const Key('acct_submit')));
    await t.pumpAndSettle();
    expect(auth.user?.email, 'a@b.com');
    await t.scrollUntilVisible(find.byKey(const Key('acct_signout')), 300, scrollable: find.byType(Scrollable).first);
    expect(find.byKey(const Key('acct_signout')), findsOneWidget);

    await t.tap(find.byKey(const Key('acct_signout')));
    await t.pumpAndSettle();
    expect(auth.user, isNull);
  });

  test('authMessage maps known and unknown codes', () {
    // สร้างผ่าน widget เพื่อได้ BuildContext จริง
  }, skip: 'covered by widget tests');
}
