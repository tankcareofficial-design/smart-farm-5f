import '../core/ui/app_icons.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/localization/app_localizations.dart';
import '../core/theme/sf_colors.dart';
import '../models/wifi_network.dart';
import '../services/box_wifi.dart';
import '../services/firebase_cloud_farm_service.dart';
import '../stores/add_controller_flow.dart';
import '../widgets/friendly.dart';

/// ผลลัพธ์เมื่อเพิ่มกล่องสำเร็จ
class AddedController {
  const AddedController({
    required this.deviceId,
    required this.name,
    required this.stationIp,
    required this.wifiName,
  });
  final String deviceId;
  final String name;
  final String stationIp;
  final String wifiName;
}

/// เพิ่มกล่องควบคุมทีละขั้น (แบบแอปกล้อง) ตัวใหญ่ อ่านง่าย มีแอนิเมชัน
class AddControllerScreen extends StatefulWidget {
  const AddControllerScreen({super.key, this.flow, this.pollEnabled = true});

  /// inject ในเทสต์
  final AddControllerFlow? flow;
  final bool pollEnabled;

  @override
  State<AddControllerScreen> createState() => _AddControllerScreenState();
}

class _AddControllerScreenState extends State<AddControllerScreen> {
  late final AddControllerFlow _flow =
      widget.flow ??
      AddControllerFlow(cloud: FirebaseCloudFarmService(), box: Esp32BoxSetup());
  final _password = TextEditingController();
  final _name = TextEditingController();
  bool _hide = true;
  Timer? _poll;
  AddStep? _pollingFor;

  String _t(String th, String en) => context.l10n.text(th, en);

  @override
  void initState() {
    super.initState();
    _flow.addListener(_onFlow);
  }

  @override
  void dispose() {
    _poll?.cancel();
    _flow.removeListener(_onFlow);
    if (widget.flow == null) {
      final b = _flow.box;
      if (b is Esp32BoxSetup) b.close();
      _flow.dispose();
    }
    _password.dispose();
    _name.dispose();
    super.dispose();
  }

  void _onFlow() {
    final s = _flow.step;
    if (s == _pollingFor) return;
    _poll?.cancel();
    _poll = null;
    _pollingFor = null;
    if (!widget.pollEnabled) return;
    if (s == AddStep.joinBox) {
      _pollingFor = s;
      _poll = Timer.periodic(const Duration(seconds: 2), (_) => _flow.tryFindBox());
      // ให้แอปต่อ Wi-Fi ของกล่องเอง ผู้ใช้แค่กด "เชื่อมต่อ" ในหน้าต่างของโทรศัพท์
      unawaited(_flow.autoJoin());
    } else if (s == AddStep.backHome) {
      _pollingFor = s;
      _poll = Timer.periodic(
        const Duration(seconds: 3),
        (_) => _flow.tryClaim(_defaultName()),
      );
    }
  }

  String _defaultName() => _t('กล่องควบคุมฟาร์ม', 'Farm controller');

  int get _dot => switch (_flow.step) {
    AddStep.prepare || AddStep.account => 0,
    AddStep.joinBox => 1,
    AddStep.chooseWifi || AddStep.password => 2,
    AddStep.connecting || AddStep.backHome => 3,
    AddStep.done => 4,
  };

  String? _errorText(String? code) => switch (code) {
    null => null,
    'need-internet' => _t(
      'ยังไม่มีอินเทอร์เน็ต กรุณาเชื่อมต่อ Wi-Fi บ้านหรืออินเทอร์เน็ตมือถือ แล้วกด "ลองอีกครั้ง"',
      'No internet yet. Please connect to home Wi-Fi or mobile data, then tap "Try again".',
    ),
    'account-failed' => _t(
      'ยังเตรียมการไม่สำเร็จ กรุณาลองอีกครั้งในอีกสักครู่',
      'Could not get ready. Please try again in a moment.',
    ),
    'no-wifi' => _t(
      'กล่องยังไม่พบ Wi-Fi บ้าน กรุณาวางกล่องให้ใกล้เราเตอร์ แล้วกดค้นหาอีกครั้ง',
      'The box cannot see your home Wi-Fi. Move it closer to the router and search again.',
    ),
    'box-lost' => _t(
      'โทรศัพท์หลุดจาก Wi-Fi ของกล่อง กรุณาเชื่อม Wi-Fi ของกล่องอีกครั้ง',
      'The phone left the box Wi-Fi. Please join the box Wi-Fi again.',
    ),
    'wifi-failed' => _t(
      'กล่องเชื่อม Wi-Fi บ้านไม่สำเร็จ กรุณาตรวจสอบรหัสผ่าน แล้วลองอีกครั้ง',
      'The box could not join your Wi-Fi. Please check the password and try again.',
    ),
    'owned-by-other' => _t(
      'กล่องนี้ถูกเพิ่มไว้ในบัญชีอื่นแล้ว กรุณาให้เจ้าของเดิมนำกล่องออกจากบัญชีก่อน',
      'This box is already in another account. Ask its owner to remove it first.',
    ),
    _ => _t('เกิดข้อผิดพลาด กรุณาลองอีกครั้ง', 'Something went wrong. Please try again.'),
  };

  Future<bool> _confirmLeave() async {
    if (_flow.step == AddStep.prepare || _flow.step == AddStep.done) return true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(_t('ออกจากการเพิ่มกล่อง?', 'Stop adding the box?')),
        content: Text(
          _t('สามารถเริ่มเพิ่มกล่องใหม่ได้ทุกเมื่อ', 'You can start again any time.'),
          style: const TextStyle(fontSize: 17),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(_t('ทำต่อ', 'Continue'), style: const TextStyle(fontSize: 17)),
          ),
          TextButton(
            key: const Key('add_leave_yes'),
            onPressed: () => Navigator.pop(c, true),
            child: Text(_t('ออก', 'Leave'), style: const TextStyle(fontSize: 17)),
          ),
        ],
      ),
    );
    return ok == true;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _flow,
      builder: (context, _) {
        final step = _flow.step;
        return PopScope(
          canPop: step == AddStep.prepare || step == AddStep.done,
          onPopInvokedWithResult: (didPop, _) async {
            if (didPop) return;
            if (step == AddStep.chooseWifi || step == AddStep.password) {
              _flow.back();
              return;
            }
            final nav = Navigator.of(context);
            if (await _confirmLeave()) nav.pop();
          },
          child: Scaffold(
            appBar: AppBar(
              title: Text(
                _t('เพิ่มกล่องควบคุม', 'Add a controller'),
                style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 21),
              ),
            ),
            body: SafeArea(
              child: Column(
                children: [
                  const SizedBox(height: 6),
                  StepDots(count: 5, current: _dot),
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 350),
                      switchInCurve: Curves.easeOutCubic,
                      transitionBuilder: (child, a) => FadeTransition(
                        opacity: a,
                        child: SlideTransition(
                          position: Tween(
                            begin: const Offset(.12, 0),
                            end: Offset.zero,
                          ).animate(a),
                          child: child,
                        ),
                      ),
                      child: KeyedSubtree(
                        key: ValueKey(step),
                        child: _page(step),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _layout({
    required Widget art,
    required String title,
    String? body,
    List<Widget> middle = const [],
    List<Widget> actions = const [],
  }) {
    final err = _errorText(_flow.error);
    return ListView(
      padding: const EdgeInsets.fromLTRB(22, 12, 22, 28),
      children: [
        Center(child: art),
        const SizedBox(height: 8),
        Text(
          title,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w900, height: 1.3),
        ),
        if (body != null) ...[
          const SizedBox(height: 10),
          Text(
            body,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 18, height: 1.55),
          ),
        ],
        ...middle,
        if (err != null) ...[
          const SizedBox(height: 16),
          FriendlyNotice(key: const Key('add_error'), text: err, error: true),
        ],
        const SizedBox(height: 22),
        ...actions,
      ],
    );
  }

  Widget _page(AddStep step) {
    switch (step) {
      case AddStep.prepare:
        return _layout(
          art: const FriendlyPulse(icon: AppIcons.power),
          title: _t('เสียบปลั๊กกล่องควบคุม', 'Plug in the controller'),
          body: _t(
            'เสียบปลั๊กกล่อง แล้วรอประมาณ 1 นาทีให้กล่องพร้อมใช้งาน\nควรวางกล่องให้อยู่ใกล้เราเตอร์ Wi-Fi บ้าน',
            'Plug in the box and wait about 1 minute.\nKeep it near your home Wi-Fi router.',
          ),
          actions: [
            BigButton(
              key: const Key('add_start'),
              label: _t('กล่องพร้อมแล้ว ถัดไป', 'The box is ready, next'),
              icon: AppIcons.arrowRight,
              onPressed: _flow.prepareAccount,
            ),
          ],
        );
      case AddStep.account:
        return _layout(
          art: const FriendlyPulse(icon: Icons.cloud_sync_rounded, color: SFColors.info),
          title: _t('กำลังเตรียมการ', 'Getting ready'),
          body: _t(
            'กรุณารอสักครู่ แอปกำลังเตรียมกล่องให้ใช้งานกับบัญชีของคุณ',
            'Please wait while the app prepares the box for your account.',
          ),
          actions: [
            if (_flow.busy)
              const Center(child: CircularProgressIndicator())
            else
              BigButton(
                key: const Key('add_retry_account'),
                label: _t('ลองอีกครั้ง', 'Try again'),
                icon: AppIcons.refreshCw,
                onPressed: _flow.prepareAccount,
              ),
          ],
        );
      case AddStep.joinBox:
        final manual = !_flow.joiningBox &&
            _flow.joinResult != null &&
            _flow.joinResult != BoxWifiResult.joined;
        return _layout(
          art: const FriendlyPulse(icon: Icons.wifi_find_rounded, color: SFColors.info),
          title: _t('เชื่อมโทรศัพท์กับกล่อง', 'Connect your phone to the box'),
          body: manual
              ? _t(
                  'ต่อให้อัตโนมัติไม่ได้ กรุณาเปิด "ตั้งค่า" ของโทรศัพท์ > Wi-Fi แล้วเลือกเครือข่ายของกล่อง จากนั้นกลับมาที่แอปนี้',
                  'Could not connect automatically. Open phone Settings > Wi-Fi, choose the box network, then come back.',
                )
              : _t(
                  'แอปจะเชื่อมต่อ Wi-Fi ของกล่องให้เอง\nเมื่อโทรศัพท์ถาม ให้กด "เชื่อมต่อ"\nถ้าเคยล็อก Wi-Fi ของกล่องไว้ ให้กดปุ่ม BOOT ที่กล่อง 1 ครั้งก่อน',
                  'The app connects to the box for you.\nWhen the phone asks, tap "Connect".\nIf you locked the box Wi-Fi, press BOOT on the box once first.',
                ),
          middle: [
            const SizedBox(height: 18),
            if (manual) ...[
              _infoRow(AppIcons.wifi, _t('ชื่อ Wi-Fi', 'Wi-Fi name'), 'SmartFarm-xxxxxx'),
              const SizedBox(height: 10),
              _infoRow(
                AppIcons.keyRound,
                _t('รหัสผ่าน', 'Password'),
                'smartfarm123',
                copy: true,
              ),
              const SizedBox(height: 18),
              BigButton(
                key: const Key('add_auto_join'),
                label: _t('ให้แอปเชื่อมต่อให้', 'Connect for me'),
                icon: Icons.wifi_tethering_rounded,
                onPressed: _flow.autoJoin,
              ),
              const SizedBox(height: 18),
            ],
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 3),
                ),
                const SizedBox(width: 12),
                Flexible(
                  child: Text(
                    _flow.joiningBox
                        ? _t('กำลังเชื่อมต่อกล่อง...', 'Connecting to the box...')
                        : _t('กำลังค้นหากล่องให้อัตโนมัติ...', 'Looking for the box...'),
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            if (_flow.findTries >= 15 && manual) ...[
              const SizedBox(height: 16),
              FriendlyNotice(
                icon: AppIcons.lightbulb,
                text: _t(
                  'ยังไม่พบกล่อง หากโทรศัพท์ถามว่า "Wi-Fi นี้ไม่มีอินเทอร์เน็ต" กรุณาเลือก "ใช้ต่อ" หรือ "เชื่อมต่อต่อไป"',
                  'Still looking. If the phone says "No internet", choose "Stay connected".',
                ),
              ),
            ],
          ],
        );
      case AddStep.chooseWifi:
        return _layout(
          art: const FriendlyPulse(icon: AppIcons.house, size: 120),
          title: _t('เลือก Wi-Fi บ้าน', 'Choose your home Wi-Fi'),
          body: _t(
            'เลือก Wi-Fi ที่ต้องการให้กล่องใช้งาน',
            'Pick the Wi-Fi the box should use.',
          ),
          middle: [
            const SizedBox(height: 14),
            for (final n in _flow.networks) _wifiTile(n),
          ],
          actions: [
            BigButton(
              key: const Key('add_rescan'),
              outlined: true,
              busy: _flow.busy,
              label: _t('ค้นหา Wi-Fi อีกครั้ง', 'Search again'),
              icon: AppIcons.refreshCw,
              onPressed: _flow.rescan,
            ),
          ],
        );
      case AddStep.password:
        return _layout(
          art: const FriendlyPulse(icon: AppIcons.lock, size: 120),
          title: _t('ใส่รหัส Wi-Fi บ้าน', 'Enter the Wi-Fi password'),
          body: _flow.ssid,
          middle: [
            const SizedBox(height: 18),
            BigField(
              key: const Key('add_wifi_pass'),
              controller: _password,
              label: _t('รหัสผ่าน Wi-Fi', 'Wi-Fi password'),
              icon: AppIcons.keyRound,
              obscure: _hide,
              onToggleObscure: () => setState(() => _hide = !_hide),
              onSubmitted: (_) => _flow.connect(_password.text),
            ),
          ],
          actions: [
            BigButton(
              key: const Key('add_connect'),
              label: _t('เชื่อมต่อ', 'Connect'),
              icon: AppIcons.check,
              onPressed: () => _flow.connect(_password.text),
            ),
            const SizedBox(height: 10),
            BigButton(
              outlined: true,
              label: _t('เลือก Wi-Fi อื่น', 'Choose another Wi-Fi'),
              onPressed: _flow.back,
            ),
          ],
        );
      case AddStep.connecting:
        return _layout(
          art: const FriendlyPulse(icon: Icons.settings_input_antenna_rounded),
          title: _t('กำลังตั้งค่ากล่อง', 'Setting up the box'),
          body: _t('อาจใช้เวลาประมาณ 30 วินาที', 'This may take about 30 seconds.'),
          middle: [
            const SizedBox(height: 18),
            _checkRow(_t('ส่งข้อมูลบัญชีให้กล่อง', 'Sending account details'), 0),
            _checkRow(_t('กล่องกำลังเชื่อม Wi-Fi บ้าน', 'Box joining home Wi-Fi'), 1),
          ],
        );
      case AddStep.backHome:
        return _layout(
          art: const FriendlyPulse(icon: AppIcons.wifi),
          title: _t('กลับไปใช้ Wi-Fi บ้าน', 'Switch back to home Wi-Fi'),
          body: _t(
            'กล่องเชื่อม Wi-Fi บ้านแล้ว\nโทรศัพท์จะกลับไปใช้ Wi-Fi บ้านเอง รอสักครู่ แอปจะทำขั้นตอนสุดท้ายให้เอง\nหากไม่กลับ ให้เปิด Wi-Fi บ้านหรืออินเทอร์เน็ตมือถือด้วยตนเอง',
            'The box is on your home Wi-Fi.\nYour phone will switch back by itself. Please wait, the app will finish.\nIf it does not, turn on home Wi-Fi or mobile data yourself.',
          ),
          middle: [
            const SizedBox(height: 18),
            if (_flow.error == null)
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 3),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    _t('กำลังเพิ่มกล่องเข้าบัญชี...', 'Adding the box to your account...'),
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
          ],
        );
      case AddStep.done:
        return _layout(
          art: const Padding(
            padding: EdgeInsets.all(24),
            child: SuccessBurst(),
          ),
          title: _t('เพิ่มกล่องเรียบร้อยแล้ว', 'Your controller is ready'),
          body: _flow.cloudSupported
              ? _t(
                  'ตั้งชื่อกล่องให้จำง่าย (เปลี่ยนภายหลังได้)',
                  'Give the box a name you will remember (you can change it later).',
                )
              : _t(
                  'กล่องนี้ใช้งานในบ้านได้แล้ว หากต้องการดูจากนอกบ้าน กรุณาอัปเดตกล่องในเมนูตั้งค่า > อัปเดต',
                  'The box works at home now. To see it from outside, please update it in Settings > Updates.',
                ),
          middle: [
            const SizedBox(height: 18),
            BigField(
              key: const Key('add_name'),
              controller: _name,
              label: _t('ชื่อกล่อง เช่น แปลงผักหลังบ้าน', 'Name, e.g. Backyard garden'),
              icon: AppIcons.pencil,
            ),
          ],
          actions: [
            BigButton(
              key: const Key('add_finish'),
              label: _t('เสร็จสิ้น', 'Done'),
              icon: AppIcons.check,
              onPressed: _finish,
            ),
          ],
        );
    }
  }

  Future<void> _finish() async {
    final name = _name.text.trim().isEmpty ? _defaultName() : _name.text.trim();
    await _flow.rename(name);
    if (!mounted) return;
    Navigator.of(context).pop(
      AddedController(
        deviceId: _flow.deviceId,
        name: name,
        stationIp: _flow.stationIp,
        wifiName: _flow.ssid,
      ),
    );
  }

  Widget _infoRow(IconData icon, String label, String value, {bool copy = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(icon, size: 28),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: const TextStyle(fontSize: 15)),
                Text(
                  value,
                  style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w900),
                ),
              ],
            ),
          ),
          if (copy)
            TextButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: value));
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(_t('คัดลอกรหัสผ่านแล้ว', 'Password copied'))),
                );
              },
              icon: const Icon(Icons.copy_rounded),
              label: Text(_t('คัดลอก', 'Copy'), style: const TextStyle(fontSize: 16)),
            ),
        ],
      ),
    );
  }

  Widget _wifiTile(WifiNetwork n) {
    final bars = n.rssi >= -60
        ? AppIcons.wifi
        : n.rssi >= -75
        ? Icons.wifi_2_bar_rounded
        : Icons.wifi_1_bar_rounded;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          key: Key('add_wifi_${n.ssid}'),
          borderRadius: BorderRadius.circular(16),
          onTap: () => _flow.chooseWifi(n.ssid),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
            child: Row(
              children: [
                Icon(bars, size: 28),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    n.ssid,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
                  ),
                ),
                if (n.secure) const Icon(AppIcons.lock),
                const Icon(AppIcons.chevronRight, size: 28),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _checkRow(String text, int stage) {
    final done = _flow.connectStage > stage;
    final active = _flow.connectStage == stage;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 300),
            transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
            child: done
                ? const Icon(
                    AppIcons.circleCheck,
                    key: ValueKey('done'),
                    color: SFColors.primary,
                    size: 32,
                  )
                : active
                ? const SizedBox(
                    key: ValueKey('active'),
                    width: 32,
                    height: 32,
                    child: Padding(
                      padding: EdgeInsets.all(4),
                      child: CircularProgressIndicator(strokeWidth: 3),
                    ),
                  )
                : const Icon(
                    Icons.radio_button_unchecked_rounded,
                    key: ValueKey('wait'),
                    size: 32,
                  ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 18,
                fontWeight: active ? FontWeight.w800 : FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
