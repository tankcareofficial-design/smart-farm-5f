import '../core/ui/app_icons.dart';
import 'package:flutter/material.dart';

import '../core/localization/app_localizations.dart';
import '../core/theme/sf_colors.dart';
import '../services/auth_scope.dart';
import '../services/auth_service.dart';
import '../widgets/friendly.dart';
import 'account_screen.dart' show authMessage;
import 'phone_sign_in_screen.dart';

/// หน้าแรกก่อนใช้งาน: เข้าสู่ระบบ / สมัครใช้งาน (บังคับ เหมือนแอปกล้อง)
class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key});

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  final _email = TextEditingController();
  final _pass = TextEditingController();
  final _name = TextEditingController();
  bool _signup = false, _busy = false, _hide = true;
  String? _error, _info;

  String _t(String th, String en) => context.l10n.text(th, en);

  @override
  void dispose() {
    _email.dispose();
    _pass.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() job, {String? ok}) async {
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    try {
      await job();
      if (mounted && ok != null) setState(() => _info = ok);
    } on AuthFailure catch (e) {
      if (mounted) setState(() => _error = authMessage(context, e.code, e.detail));
    } catch (_) {
      if (mounted) setState(() => _error = authMessage(context, 'network'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _submit(AuthService auth) => _run(() async {
    if (_email.text.trim().isEmpty || _pass.text.isEmpty) {
      throw const AuthFailure('invalid-email');
    }
    if (_signup) {
      await auth.signUp(_email.text, _pass.text, _name.text);
    } else {
      await auth.signIn(_email.text, _pass.text);
    }
  });

  void _forgot(AuthService auth) => _run(
    () async {
      if (_email.text.trim().isEmpty) throw const AuthFailure('invalid-email');
      await auth.sendReset(_email.text);
    },
    ok: _t(
      'ส่งลิงก์สำหรับตั้งรหัสผ่านใหม่ไปที่อีเมลแล้ว กรุณาตรวจสอบกล่องจดหมาย (รวมถึงจดหมายขยะ)',
      'A reset link was sent. Please check your inbox (and spam).',
    ),
  );

  @override
  Widget build(BuildContext context) {
    final auth = AuthScope.of(context);
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
          children: [
            Center(
              child: TweenAnimationBuilder<double>(
                tween: Tween(
                  begin: (MediaQuery.maybeDisableAnimationsOf(context) ?? false) ? 1 : 0.6,
                  end: 1,
                ),
                duration: const Duration(milliseconds: 900),
                curve: Curves.elasticOut,
                builder: (context, v, child) => Transform.scale(scale: v, child: child),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(30),
                  child: Image.asset('assets/icon/app_icon.png', width: 112, height: 112),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              _t('ยินดีต้อนรับสู่ Smartfarm+', 'Welcome to Smartfarm+'),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 27,
                fontWeight: FontWeight.w900,
                color: SFColors.primaryDark,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _t(
                'ดูแลฟาร์มของคุณได้ง่าย ๆ จากโทรศัพท์',
                'Look after your farm easily from your phone',
              ),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 18, height: 1.4),
            ),
            const SizedBox(height: 24),
            SegmentedButton<bool>(
              showSelectedIcon: false,
              style: const ButtonStyle(
                minimumSize: WidgetStatePropertyAll(Size.fromHeight(54)),
                textStyle: WidgetStatePropertyAll(
                  TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
              ),
              segments: [
                ButtonSegment(
                  value: false,
                  label: Text(_t('เข้าสู่ระบบ', 'Sign in'), key: const Key('welcome_mode_signin')),
                ),
                ButtonSegment(
                  value: true,
                  label: Text(_t('สมัครใช้งาน', 'Sign up'), key: const Key('welcome_mode_signup')),
                ),
              ],
              selected: {_signup},
              onSelectionChanged: _busy
                  ? null
                  : (v) => setState(() {
                      _signup = v.first;
                      _error = null;
                      _info = null;
                    }),
            ),
            const SizedBox(height: 20),
            AnimatedSize(
              duration: const Duration(milliseconds: 250),
              curve: Curves.easeOutCubic,
              child: _signup
                  ? Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: BigField(
                        key: const Key('welcome_name'),
                        controller: _name,
                        label: _t('ชื่อของคุณ', 'Your name'),
                        icon: AppIcons.user,
                        textInputAction: TextInputAction.next,
                      ),
                    )
                  : const SizedBox(width: double.infinity),
            ),
            BigField(
              key: const Key('welcome_email'),
              controller: _email,
              label: _t('อีเมล', 'Email'),
              icon: Icons.email_rounded,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.email],
            ),
            const SizedBox(height: 14),
            BigField(
              key: const Key('welcome_pass'),
              controller: _pass,
              label: _signup
                  ? _t('ตั้งรหัสผ่าน (อย่างน้อย 6 ตัว)', 'Choose a password (6+ characters)')
                  : _t('รหัสผ่าน', 'Password'),
              icon: AppIcons.lock,
              obscure: _hide,
              onToggleObscure: () => setState(() => _hide = !_hide),
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submit(auth),
              autofillHints: const [AutofillHints.password],
            ),
            if (_error != null) ...[
              const SizedBox(height: 14),
              FriendlyNotice(key: const Key('welcome_error'), text: _error!, error: true),
            ],
            if (_info != null) ...[
              const SizedBox(height: 14),
              FriendlyNotice(text: _info!),
            ],
            const SizedBox(height: 20),
            BigButton(
              key: const Key('welcome_submit'),
              busy: _busy,
              label: _signup ? _t('สมัครใช้งาน', 'Create account') : _t('เข้าสู่ระบบ', 'Sign in'),
              icon: _signup ? Icons.person_add_rounded : AppIcons.logIn,
              onPressed: () => _submit(auth),
            ),
            if (!_signup) ...[
              const SizedBox(height: 8),
              TextButton(
                key: const Key('welcome_forgot'),
                onPressed: _busy ? null : () => _forgot(auth),
                child: Text(
                  _t('ลืมรหัสผ่าน', 'Forgot password'),
                  style: const TextStyle(fontSize: 17),
                ),
              ),
            ],
            if (auth.supportsGoogle || auth.supportsPhone) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  const Expanded(child: Divider()),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text(_t('หรือ', 'or'), style: const TextStyle(fontSize: 17)),
                  ),
                  const Expanded(child: Divider()),
                ],
              ),
              const SizedBox(height: 10),
            ],
            if (auth.supportsGoogle) ...[
              BigButton(
                key: const Key('welcome_google'),
                outlined: true,
                busy: _busy,
                label: _t('เข้าสู่ระบบด้วย Google', 'Continue with Google'),
                icon: AppIcons.circleUser,
                onPressed: () => _run(auth.signInWithGoogle),
              ),
              const SizedBox(height: 12),
            ],
            if (auth.supportsPhone)
              BigButton(
                key: const Key('welcome_phone'),
                outlined: true,
                label: _t('เข้าสู่ระบบด้วยเบอร์โทร', 'Continue with phone number'),
                icon: AppIcons.smartphone,
                onPressed: _busy
                    ? null
                    : () => Navigator.of(context).push(
                        MaterialPageRoute<void>(builder: (_) => const PhoneSignInScreen()),
                      ),
              ),
            const SizedBox(height: 16),
            Text(
              _t(
                'เมื่อเข้าสู่ระบบแล้ว คุณสามารถดูฟาร์มได้ทั้งในบ้านและนอกบ้าน\nกล่องควบคุมยังทำงานตามตารางเวลาได้ แม้ไม่มีอินเทอร์เน็ต',
                'Once signed in you can see your farm at home and away.\nThe controller keeps its schedule even without internet.',
              ),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                height: 1.5,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
