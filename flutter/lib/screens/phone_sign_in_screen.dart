import '../core/ui/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/localization/app_localizations.dart';
import '../services/auth_scope.dart';
import '../services/auth_service.dart';
import '../widgets/friendly.dart';
import 'account_screen.dart' show authMessage;

/// เข้าสู่ระบบด้วยเบอร์โทร: ใส่เบอร์ -> รับรหัส SMS 6 หลัก -> ยืนยัน
/// เมื่อเข้าสู่ระบบสำเร็จ หน้านี้ปิดเอง (AuthGate พาไปหน้าฟาร์มของฉัน)
class PhoneSignInScreen extends StatefulWidget {
  const PhoneSignInScreen({super.key});

  @override
  State<PhoneSignInScreen> createState() => _PhoneSignInScreenState();
}

class _PhoneSignInScreenState extends State<PhoneSignInScreen> {
  final _phone = TextEditingController();
  final _code = TextEditingController();
  String? _verificationId;
  String _sentTo = '';
  bool _busy = false;
  String? _error;

  String _t(String th, String en) => context.l10n.text(th, en);

  @override
  void dispose() {
    _phone.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _send(AuthService auth) async {
    final e164 = normalizeThaiPhone(_phone.text);
    if (e164.isEmpty) {
      setState(() => _error = authMessage(context, 'invalid-phone-number'));
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final id = await auth.sendPhoneCode(e164);
      if (!mounted) return;
      if (id.isEmpty) {
        Navigator.of(context).pop(); // ยืนยันเองอัตโนมัติแล้ว
        return;
      }
      setState(() {
        _verificationId = id;
        _sentTo = _phone.text.trim();
        _code.clear();
      });
    } on AuthFailure catch (e) {
      if (mounted) setState(() => _error = authMessage(context, e.code, e.detail));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirm(AuthService auth) async {
    if (_code.text.trim().length < 6) {
      setState(() => _error = authMessage(context, 'invalid-verification-code'));
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await auth.confirmPhoneCode(_verificationId!, _code.text);
      if (mounted) Navigator.of(context).pop();
    } on AuthFailure catch (e) {
      if (mounted) setState(() => _error = authMessage(context, e.code, e.detail));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = AuthScope.of(context);
    final codeStep = _verificationId != null;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _t('เข้าสู่ระบบด้วยเบอร์โทร', 'Sign in with phone'),
          style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 21),
        ),
      ),
      body: SafeArea(
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 300),
          child: ListView(
            key: ValueKey(codeStep),
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
            children: [
              Center(
                child: FriendlyPulse(
                  icon: codeStep ? Icons.sms_rounded : AppIcons.smartphone,
                  size: 120,
                ),
              ),
              Text(
                codeStep
                    ? _t('ใส่รหัสยืนยัน 6 หลัก', 'Enter the 6-digit code')
                    : _t('ใส่เบอร์โทรศัพท์ของคุณ', 'Enter your phone number'),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 8),
              Text(
                codeStep
                    ? _t('ส่งรหัสทาง SMS ไปที่ $_sentTo แล้ว', 'A code was sent by SMS to $_sentTo')
                    : _t('ระบบจะส่งรหัสยืนยันทาง SMS', 'We will send a code by SMS'),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 18, height: 1.5),
              ),
              const SizedBox(height: 22),
              if (!codeStep)
                BigField(
                  key: const Key('phone_number'),
                  controller: _phone,
                  label: _t('เบอร์โทรศัพท์ เช่น 081 234 5678', 'Phone, e.g. 081 234 5678'),
                  icon: Icons.phone_rounded,
                  keyboardType: TextInputType.phone,
                  autofillHints: const [AutofillHints.telephoneNumber],
                  onSubmitted: (_) => _send(auth),
                )
              else
                TextField(
                  key: const Key('phone_code'),
                  controller: _code,
                  keyboardType: TextInputType.number,
                  textAlign: TextAlign.center,
                  maxLength: 6,
                  autofillHints: const [AutofillHints.oneTimeCode],
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  style: const TextStyle(
                    fontSize: 34,
                    letterSpacing: 14,
                    fontWeight: FontWeight.w900,
                  ),
                  decoration: InputDecoration(
                    counterText: '',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                  onSubmitted: (_) => _confirm(auth),
                ),
              if (_error != null) ...[
                const SizedBox(height: 14),
                FriendlyNotice(key: const Key('phone_error'), text: _error!, error: true),
              ],
              const SizedBox(height: 22),
              BigButton(
                key: const Key('phone_submit'),
                busy: _busy,
                label: codeStep ? _t('ยืนยัน', 'Confirm') : _t('ส่งรหัส', 'Send code'),
                icon: codeStep ? AppIcons.check : Icons.send_rounded,
                onPressed: () => codeStep ? _confirm(auth) : _send(auth),
              ),
              if (codeStep) ...[
                const SizedBox(height: 10),
                BigButton(
                  outlined: true,
                  label: _t('เปลี่ยนเบอร์ / ขอรหัสใหม่', 'Change number / resend'),
                  onPressed: _busy
                      ? null
                      : () => setState(() {
                          _verificationId = null;
                          _error = null;
                        }),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
