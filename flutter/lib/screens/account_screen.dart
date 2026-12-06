import 'package:flutter/material.dart';

import '../core/localization/app_localizations.dart';
import '../models/output_device.dart';
import '../services/auth_scope.dart';
import '../services/auth_service.dart';
import '../services/device_repository.dart';

/// ข้อความไทย/อังกฤษสำหรับ [AuthFailure]
String authMessage(BuildContext context, String code, [String detail = '']) {
  String t(String th, String en) => context.l10n.text(th, en);
  final d = detail.toUpperCase();
  if (d.contains('CONFIGURATION_NOT_FOUND') ||
      d.contains('API KEY') ||
      d.contains('API_KEY') ||
      code == 'operation-not-allowed') {
    return t(
      'ระบบบัญชียังไม่พร้อมใช้งาน กรุณาลองใหม่ภายหลัง',
      'Accounts are not ready yet - please try later',
    );
  }
  switch (code) {
    case 'invalid-email':
      return t('รูปแบบอีเมลไม่ถูกต้อง', 'That email address looks wrong');
    case 'user-not-found':
    case 'wrong-password':
    case 'invalid-credential':
    case 'invalid-login-credentials':
      return t('อีเมลหรือรหัสผ่านไม่ถูกต้อง', 'Wrong email or password');
    case 'email-already-in-use':
      return t(
        'อีเมลนี้สมัครไว้แล้ว กรุณาเข้าสู่ระบบ',
        'This email is already registered - try signing in',
      );
    case 'weak-password':
      return t(
        'รหัสผ่านสั้นเกินไป (อย่างน้อย 6 ตัวอักษร)',
        'Password is too short (min 6 characters)',
      );
    case 'too-many-requests':
      return t(
        'ลองหลายครั้งเกินไป กรุณารอสักครู่',
        'Too many tries - wait a moment',
      );
    case 'requires-recent-login':
      return t(
        'เพื่อความปลอดภัย กรุณาออกจากระบบแล้วเข้าสู่ระบบใหม่ก่อนลบบัญชี',
        'For safety, sign in again before deleting the account',
      );
    case 'unavailable':
      return t('ระบบบัญชียังไม่เปิดให้ใช้', 'Accounts are not available yet');
    case 'google-canceled':
      return t(
        'ยังไม่ได้เข้าสู่ระบบด้วย Google กรุณาลองอีกครั้ง หรือเข้าสู่ระบบด้วยอีเมล',
        'Google sign-in did not finish. Please try again or use email.',
      );
    case 'google-failed':
      return t(
        'เข้าสู่ระบบด้วย Google ไม่สำเร็จ กรุณาเข้าสู่ระบบด้วยอีเมลแทน',
        'Google sign-in failed. Please use email instead.',
      );
    case 'account-exists-with-different-credential':
      return t(
        'อีเมลนี้เคยสมัครด้วยรหัสผ่านไว้แล้ว กรุณาเข้าสู่ระบบด้วยอีเมลและรหัสผ่าน',
        'This email already has a password account. Please sign in with email.',
      );
    case 'invalid-phone-number':
      return t('เบอร์โทรศัพท์ไม่ถูกต้อง', 'That phone number looks wrong');
    case 'invalid-verification-code':
      return t('รหัสยืนยันไม่ถูกต้อง กรุณาตรวจสอบอีกครั้ง', 'Wrong code. Please check it.');
    case 'session-expired':
    case 'code-expired':
      return t('รหัสหมดอายุ กรุณาขอรหัสใหม่', 'The code expired. Please ask for a new one.');
    case 'billing-not-enabled':
    case 'quota-exceeded':
      return t(
        'ขณะนี้ยังส่ง SMS ไม่ได้ กรุณาเข้าสู่ระบบด้วยอีเมลหรือ Google',
        'SMS cannot be sent right now. Please use email or Google.',
      );
    case 'timeout':
    case 'network':
    case 'network-request-failed':
      return t(
        'ไม่สามารถเชื่อมต่ออินเทอร์เน็ตได้ กรุณาลองอีกครั้ง',
        'No internet connection - try again',
      );
    default:
      debugPrint('auth error $code: $detail');
      return t(
        'ดำเนินการไม่สำเร็จ กรุณาลองอีกครั้ง',
        'Something went wrong - try again',
      );
  }
}

/// เข้าสู่ระบบ / สมัคร / ออกจากระบบ / สำรอง-กู้คืนรายการอุปกรณ์ / ลบบัญชี
/// ไม่จำเป็นต้องล็อกอินเพื่อควบคุมกล่อง (Local-first)
class AccountScreen extends StatefulWidget {
  const AccountScreen({super.key, this.devices});

  /// ใช้ inject ในเทสต์
  final DeviceRepository? devices;

  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  final _email = TextEditingController();
  final _pass = TextEditingController();
  final _name = TextEditingController();
  bool _signup = false, _busy = false, _hide = true;
  String? _error, _info;

  late final DeviceRepository _devices = widget.devices ?? DeviceRepository();

  String _t(String th, String en) => context.l10n.text(th, en);

  @override
  void dispose() {
    _email.dispose();
    _pass.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() job, {String? ok}) async {
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    try {
      await job();
      if (mounted) setState(() => _info = ok);
    } on AuthFailure catch (e) {
      if (mounted) {
        setState(() => _error = authMessage(context, e.code, e.detail));
      }
    } catch (_) {
      if (mounted) setState(() => _error = authMessage(context, 'network'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submit(AuthService auth) => _run(() async {
    if (_email.text.trim().isEmpty || _pass.text.isEmpty) {
      throw const AuthFailure('invalid-email');
    }
    if (_signup) {
      await auth.signUp(_email.text, _pass.text, _name.text);
    } else {
      await auth.signIn(_email.text, _pass.text);
    }
    _pass.clear();
  });

  Future<void> _reset(AuthService auth) => _run(
    () async {
      if (_email.text.trim().isEmpty) throw const AuthFailure('invalid-email');
      await auth.sendReset(_email.text);
    },
    ok: _t(
      'ส่งลิงก์ตั้งรหัสผ่านใหม่ไปยังอีเมลแล้ว (ตรวจสอบกล่องจดหมายขยะด้วย)',
      'Reset link sent - check your inbox and spam',
    ),
  );

  Future<void> _backup(AuthService auth) => _run(() async {
    final list = await _devices.load();
    await auth.pushBackup({
      'devices': (list ?? const []).map((d) => d.toJson()).toList(),
      'deviceCount': list?.length ?? 0,
    });
  }, ok: _t('สำรองรายการอุปกรณ์เรียบร้อย', 'Device list backed up'));

  Future<void> _restore(AuthService auth) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(_t('กู้คืนรายการอุปกรณ์?', 'Restore device list?')),
        content: Text(
          _t(
            'รายการอุปกรณ์ในแอปนี้จะถูกแทนที่ด้วยข้อมูลที่สำรองไว้ (ไม่กระทบสถานะรีเลย์ในกล่อง)',
            'The device list in this app is replaced by the cloud copy (relay state in the controller is not changed).',
          ),
        ),
        actions: [
          TextButton(
            key: const Key('acct_restore_no'),
            onPressed: () => Navigator.pop(c, false),
            child: Text(_t('ยกเลิก', 'Cancel')),
          ),
          TextButton(
            key: const Key('acct_restore_yes'),
            onPressed: () => Navigator.pop(c, true),
            child: Text(_t('กู้คืน', 'Restore')),
          ),
        ],
      ),
    );
    if (yes != true) return;
    await _run(
      () async {
        final data = await auth.pullBackup();
        final raw = data?['devices'];
        if (raw is! List) throw const AuthFailure('no-backup');
        // ใช้ fromJson ตรวจรูปแบบก่อนเขียนทับ
        final list = raw
            .map(
              (e) => OutputDevice.fromJson(Map<String, Object?>.from(e as Map)),
            )
            .toList();
        await _devices.save(list);
      },
      ok: _t(
        'กู้คืนแล้ว ปิดแล้วเปิดแอปใหม่เพื่อให้เห็นรายการล่าสุด',
        'Restored - restart the app to see the list',
      ),
    );
  }

  Future<void> _delete(AuthService auth) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(_t('ลบบัญชี?', 'Delete account?')),
        content: Text(
          _t(
            'ลบบัญชีและข้อมูลสำรองบนคลาวด์ทั้งหมด กู้คืนไม่ได้ (ข้อมูลในโทรศัพท์และในกล่องจะไม่ถูกลบ)',
            'This deletes the account and cloud backup. It cannot be undone (data on the phone and controller stays).',
          ),
        ),
        actions: [
          TextButton(
            key: const Key('acct_delete_no'),
            onPressed: () => Navigator.pop(c, false),
            child: Text(_t('ยกเลิก', 'Cancel')),
          ),
          TextButton(
            key: const Key('acct_delete_yes'),
            onPressed: () => Navigator.pop(c, true),
            child: Text(
              _t('ลบบัญชี', 'Delete'),
              style: const TextStyle(color: Colors.red),
            ),
          ),
        ],
      ),
    );
    if (yes == true) await _run(auth.deleteAccount);
  }

  @override
  Widget build(BuildContext context) {
    final auth = AuthScope.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _t('บัญชีและสำรองข้อมูล', 'Account and backup'),
          style: const TextStyle(fontWeight: FontWeight.w900),
        ),
      ),
      body: ListenableBuilder(
        listenable: auth,
        builder: (context, _) {
          final u = auth.user;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (!auth.available)
                _note(
                  Icons.cloud_off_rounded,
                  _t(
                    'ระบบบัญชียังไม่เปิดใช้ในแอปนี้ คุณยังควบคุมกล่องผ่าน Wi-Fi ของกล่องได้ตามปกติโดยไม่ต้องล็อกอิน',
                    'Accounts are not enabled in this build. You can still control the controller over its Wi-Fi without signing in.',
                  ),
                )
              else if (u != null)
                ..._signedIn(auth, u)
              else
                ..._signedOut(auth),
            ],
          );
        },
      ),
    );
  }

  Widget _note(IconData icon, String text) => Card(
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Icon(icon),
          const SizedBox(width: 12),
          Expanded(child: Text(text, style: const TextStyle(height: 1.5))),
        ],
      ),
    ),
  );

  Widget _msg(String text, Color color, {Key? key}) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: Text(
      text,
      key: key ?? const Key('acct_msg'),
      style: TextStyle(color: color, height: 1.5, fontWeight: FontWeight.w600),
    ),
  );

  List<Widget> _signedIn(AuthService auth, AuthUser u) => [
    Card(
      child: ListTile(
        leading: CircleAvatar(
          child: Text((u.name.isEmpty ? '?' : u.name[0]).toUpperCase()),
        ),
        title: Text(u.name, key: const Key('acct_name')),
        subtitle: Text(u.label),
      ),
    ),
    const SizedBox(height: 12),
    _note(
      Icons.cloud_done_rounded,
      _t(
        'ดูสถานะฟาร์มจากนอกบ้านได้ที่หน้า "ฟาร์มของฉัน" ส่วนการเปิด-ปิดอุปกรณ์ทำได้เมื่อโทรศัพท์อยู่ใกล้กล่อง',
        'See your farm from anywhere on "My farm". Switching outputs works when the phone is near the box.',
      ),
    ),
    if (_error != null) _msg(_error!, const Color(0xFFD32F2F)),
    if (_info != null) _msg(_info!, const Color(0xFF2E7D32)),
    const SizedBox(height: 12),
    FilledButton.icon(
      key: const Key('acct_backup'),
      onPressed: _busy ? null : () => _backup(auth),
      icon: const Icon(Icons.cloud_upload_rounded),
      label: Text(_t('สำรองข้อมูลตอนนี้', 'Back up now')),
    ),
    const SizedBox(height: 8),
    OutlinedButton.icon(
      key: const Key('acct_restore'),
      onPressed: _busy ? null : () => _restore(auth),
      icon: const Icon(Icons.cloud_download_rounded),
      label: Text(_t('กู้คืนจากคลาวด์', 'Restore from cloud')),
    ),
    const SizedBox(height: 8),
    OutlinedButton.icon(
      key: const Key('acct_signout'),
      onPressed: _busy ? null : () => _run(auth.signOut),
      icon: const Icon(Icons.logout_rounded),
      label: Text(_t('ออกจากระบบ', 'Sign out')),
    ),
    const SizedBox(height: 8),
    TextButton(
      key: const Key('acct_delete'),
      onPressed: _busy ? null : () => _delete(auth),
      child: Text(
        _t('ลบบัญชี', 'Delete account'),
        style: const TextStyle(color: Colors.red),
      ),
    ),
  ];

  List<Widget> _signedOut(AuthService auth) => [
    Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SegmentedButton<bool>(
              segments: [
                ButtonSegment(
                  value: false,
                  label: Text(_t('เข้าสู่ระบบ', 'Sign in')),
                ),
                ButtonSegment(
                  value: true,
                  label: Text(_t('สมัครใหม่', 'Create account')),
                ),
              ],
              selected: {_signup},
              onSelectionChanged: (v) => setState(() {
                _signup = v.first;
                _error = null;
                _info = null;
              }),
            ),
            const SizedBox(height: 14),
            if (_signup) ...[
              TextField(
                key: const Key('acct_name_field'),
                controller: _name,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  labelText: _t('ชื่อที่แสดง', 'Display name'),
                  prefixIcon: const Icon(Icons.person_outline_rounded),
                ),
              ),
              const SizedBox(height: 10),
            ],
            TextField(
              key: const Key('acct_email'),
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                labelText: _t('อีเมล', 'Email'),
                prefixIcon: const Icon(Icons.mail_outline_rounded),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('acct_pass'),
              controller: _pass,
              obscureText: _hide,
              autofillHints: const [AutofillHints.password],
              onSubmitted: (_) => _submit(auth),
              decoration: InputDecoration(
                labelText: _t('รหัสผ่าน', 'Password'),
                prefixIcon: const Icon(Icons.lock_outline_rounded),
                suffixIcon: IconButton(
                  icon: Icon(
                    _hide
                        ? Icons.visibility_rounded
                        : Icons.visibility_off_rounded,
                  ),
                  onPressed: () => setState(() => _hide = !_hide),
                ),
              ),
            ),
            if (_error != null) _msg(_error!, const Color(0xFFD32F2F)),
            if (_info != null) _msg(_info!, const Color(0xFF2E7D32)),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: const Key('acct_submit'),
                onPressed: _busy ? null : () => _submit(auth),
                child: _busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(
                        _signup
                            ? _t('สมัครและเข้าสู่ระบบ', 'Create account')
                            : _t('เข้าสู่ระบบ', 'Sign in'),
                      ),
              ),
            ),
            if (!_signup)
              TextButton(
                key: const Key('acct_forgot'),
                onPressed: _busy ? null : () => _reset(auth),
                child: Text(_t('ลืมรหัสผ่าน?', 'Forgot password?')),
              ),
          ],
        ),
      ),
    ),
    const SizedBox(height: 12),
    _note(
      Icons.info_outline_rounded,
      _t(
        'ใช้งานแอปและควบคุมกล่องได้ครบโดยไม่ต้องล็อกอิน การล็อกอินมีไว้สำรองรายการอุปกรณ์เท่านั้น',
        'The app and controller work fully without an account. Sign in only to back up your device list.',
      ),
    ),
  ];
}
