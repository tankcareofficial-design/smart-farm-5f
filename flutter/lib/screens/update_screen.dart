import '../core/ui/app_icons.dart';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/localization/app_localizations.dart';
import '../core/ui/farm_kit.dart';
import '../home/device_reason.dart';
import '../services/esp32_http_service.dart';
import '../services/update_service.dart';

/// อัปเดตแอป (ติดตั้งทับ) และอัปเดตเฟิร์มแวร์ ESP32 ผ่าน OTA
class UpdateScreen extends StatefulWidget {
  const UpdateScreen({
    super.key,
    required this.controllerBaseUrl,
    this.service,
    this.box,
  });

  final String controllerBaseUrl;
  final UpdateService? service;

  /// ช่องทางเดียวกับทั้งแอป (ในบ้านหรือผ่านอินเทอร์เน็ต) null = ต่อตรงที่ [controllerBaseUrl]
  final Esp32HttpService? box;

  @override
  State<UpdateScreen> createState() => _UpdateScreenState();
}

class _UpdateScreenState extends State<UpdateScreen> {
  late final UpdateService _svc = widget.service ?? UpdateService();
  String _version = '-';
  int _build = 0;
  bool _checking = false, _uploading = false;
  AppUpdateInfo? _info;
  bool _checked = false;
  String? _otaMsg;
  bool _otaOk = false;
  Map<String, dynamic>? _fw;
  String? _fwMsg;
  bool _fwBusy = false;

  String _t(String th, String en) => context.l10n.text(th, en);

  Future<Map<String, dynamic>?> _otaStatus() async {
    final box = widget.box;
    if (box == null) return _svc.otaStatus(widget.controllerBaseUrl);
    try {
      return await box.otaStatus();
    } catch (_) {
      return null;
    }
  }

  /// null = กล่องรับคำสั่งแล้ว
  Future<String?> _otaCommand({required bool install}) async {
    final box = widget.box;
    if (box == null) {
      return install
          ? _svc.otaStartInstall(widget.controllerBaseUrl)
          : _svc.otaStartCheck(widget.controllerBaseUrl);
    }
    try {
      await (install ? box.otaInstall() : box.otaCheck());
      return null;
    } on Esp32HttpException catch (e) {
      return e.errorCode ?? '$e';
    } catch (e) {
      return '$e';
    }
  }

  @override
  void initState() {
    super.initState();
    PackageInfo.fromPlatform()
        .then((p) {
          if (!mounted) return;
          setState(() {
            _version = p.version;
            _build = int.tryParse(p.buildNumber) ?? 0;
          });
        })
        .catchError((_) {});
  }

  Future<void> _check() async {
    setState(() => _checking = true);
    final info = await _svc.checkApp(
      currentVersion: _version,
      currentBuild: _build,
    );
    if (!mounted) return;
    setState(() {
      _info = info;
      _checked = true;
      _checking = false;
    });
  }

  Future<void> _download() async {
    final url = _info?.apkUrl;
    if (url == null) return;
    // เปิดเบราว์เซอร์ดาวน์โหลด APK แล้วแตะติดตั้ง (ลายเซ็นเดิม = ติดตั้งทับได้)
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }

  Future<void> _pickAndFlash() async {
    final picked = await FilePicker.pickFiles(type: FileType.any);
    final path = picked.isEmpty ? null : picked.first.path;
    if (path == null || !mounted) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(_t('อัปเดตเฟิร์มแวร์?', 'Update firmware?')),
        content: Text(
          _t(
            'ต้องต่อ Wi-Fi ของกล่อง (SmartFarm-xxxxxx) อยู่ ระหว่างอัปเดตห้ามถอดไฟ ใช้เวลาประมาณ 1 นาที กล่องจะรีสตาร์ตเอง',
            'Stay connected to the controller Wi-Fi and keep power on. Takes about a minute; the controller reboots by itself.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(_t('ยกเลิก', 'Cancel')),
          ),
          TextButton(
            key: const Key('ota_confirm'),
            onPressed: () => Navigator.pop(c, true),
            child: Text(_t('อัปเดต', 'Update')),
          ),
        ],
      ),
    );
    if (yes != true) return;
    setState(() {
      _uploading = true;
      _otaMsg = null;
    });
    final err = await _svc.uploadFirmware(
      baseUrl: widget.controllerBaseUrl,
      file: File(path),
    );
    if (!mounted) return;
    setState(() {
      _uploading = false;
      _otaOk = err == null;
      _otaMsg =
          err ??
          _t(
            'อัปเดตสำเร็จ กล่องกำลังรีสตาร์ต รอสักครู่แล้วเชื่อมต่อใหม่',
            'Update sent. The controller is rebooting - reconnect in a moment.',
          );
    });
  }

  String _fwError(String code) {
    switch (code) {
      case 'pair_required':
      case 'unauthorized':
        return _t(
          'ต้องจับคู่กับกล่องก่อน: กดปุ่ม BOOT บนกล่องหนึ่งครั้ง แล้วลองใหม่ภายใน 2 นาที',
          'Pair with the controller first: press its BOOT button once, then retry within 2 minutes.',
        );
      case 'no_internet_wifi':
        return _t(
          'กล่องยังไม่ได้ต่อ Wi-Fi ที่มีอินเทอร์เน็ต (ตั้งค่า Wi-Fi ของกล่องก่อน)',
          'The controller is not on a Wi-Fi with internet yet',
        );
      case 'already_latest':
        return _t('เป็นเฟิร์มแวร์รุ่นล่าสุดแล้ว', 'Firmware is up to date');
      case 'ota_busy':
        return _t('กล่องกำลังทำงานอัปเดตอยู่', 'An update is already running');
      case 'sha256_mismatch':
        return _t(
          'ไฟล์เฟิร์มแวร์ไม่ตรงค่าตรวจสอบ ยกเลิกแล้ว (เฟิร์มแวร์เดิมยังอยู่)',
          'Firmware checksum mismatch - cancelled, old firmware kept',
        );
      case 'network':
        return _t('ต่อกล่องไม่ได้', 'Cannot reach the controller');
      default:
        if (code == 'path_not_allowed') {
          return _t('กล่องรุ่นนี้ต้องอัปเดตตอนอยู่ใน Wi-Fi เดียวกันก่อนหนึ่งครั้ง', 'Update once on the same Wi-Fi first');
        }
        if (code.startsWith('manifest_http_404')) {
          return _t(
            'ยังไม่มีรุ่นเฟิร์มแวร์ที่เผยแพร่',
            'No firmware release yet',
          );
        }
        return commandErrorText(code, thai: Localizations.localeOf(context).languageCode == 'th');
    }
  }

  Future<void> _poll({required bool untilIdle}) async {
    final before = (_fw?['currentBuild'] as num?)?.toInt();
    var rebooted = false;
    for (var i = 0; i < 400 && mounted; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      final st = await _otaStatus();
      if (!mounted) return;
      if (st == null) {
        // กล่องกำลังรีสตาร์ต
        rebooted = true;
        setState(
          () => _fwMsg = _t(
            'กล่องกำลังรีสตาร์ต...',
            'Controller is rebooting...',
          ),
        );
        continue;
      }
      setState(() => _fw = st);
      final state = st['state'] as String? ?? 'idle';
      if (state == 'error') {
        setState(() => _fwMsg = _fwError('${st['error'] ?? 'unknown'}'));
        return;
      }
      if (untilIdle && (state == 'checked' || state == 'idle')) return;
      final build = (st['currentBuild'] as num?)?.toInt();
      if (!untilIdle && state == 'idle' && (rebooted || i > 20) && before != null && build == before) {
        // บูตกลับมาด้วยรุ่นเดิม = กล่องย้อนกลับเอง (รุ่นใหม่เปิดไม่ขึ้น)
        setState(() => _fwMsg = _t('ติดตั้งไม่สำเร็จ กล่องกลับไปใช้รุ่นเดิมให้แล้ว', 'Update failed; the box went back to the old version'));
        return;
      }
      if (!untilIdle && state == 'idle') {
        setState(
          () => _fwMsg = _t(
            'อัปเดตเสร็จแล้ว กล่องใช้เฟิร์มแวร์ใหม่',
            'Update complete',
          ),
        );
        return;
      }
    }
  }

  Future<void> _fwCheck() async {
    setState(() {
      _fwBusy = true;
      _fwMsg = null;
    });
    final err = await _otaCommand(install: false);
    if (err != null) {
      if (mounted) {
        setState(() {
          _fwBusy = false;
          _fwMsg = _fwError(err);
        });
      }
      return;
    }
    await _poll(untilIdle: true);
    if (mounted) setState(() => _fwBusy = false);
  }

  Future<void> _fwInstall() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(_t('อัปเดตเฟิร์มแวร์ออนไลน์?', 'Update firmware online?')),
        content: Text(
          _t(
            'กล่องจะดาวน์โหลดเอง ตรวจความถูกต้อง แล้วรีสตาร์ต ใช้เวลาประมาณ 1-2 นาที ห้ามถอดไฟ ควรปิดอุปกรณ์ที่กำลังทำงานอยู่ก่อน',
            'The controller downloads, verifies and reboots by itself (1-2 minutes). Keep power on and switch off running outputs first.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(_t('ยกเลิก', 'Cancel')),
          ),
          TextButton(
            key: const Key('fw_confirm'),
            onPressed: () => Navigator.pop(c, true),
            child: Text(_t('อัปเดต', 'Update')),
          ),
        ],
      ),
    );
    if (yes != true) return;
    setState(() {
      _fwBusy = true;
      _fwMsg = null;
    });
    final err = await _otaCommand(install: true);
    if (err != null) {
      if (mounted) {
        setState(() {
          _fwBusy = false;
          _fwMsg = _fwError(err);
        });
      }
      return;
    }
    await _poll(untilIdle: false);
    if (mounted) setState(() => _fwBusy = false);
  }

  /// หัวการ์ด: ไอคอนสี + ชื่อ + รุ่นที่ใช้อยู่
  Widget _head(IconData icon, Color color, String title, String sub, {Key? subKey}) => Row(children: [
        Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(
            color: color.withValues(alpha: context.isDark ? .24 : .13),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Icon(icon, color: color, size: 24),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: TextStyle(color: context.titleColor, fontSize: 16, fontWeight: FontWeight.w800)),
            const SizedBox(height: 2),
            Text(sub, key: subKey, style: TextStyle(color: context.mutedColor, fontSize: 13)),
          ]),
        ),
      ]);

  Widget _result(String text, {required bool good, Key? key}) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: (good ? kLeaf : kSun).withValues(alpha: .12),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Text(text, key: key, style: TextStyle(color: context.titleColor, fontWeight: FontWeight.w700, height: 1.4)),
        ),
      );

  Widget _busyIcon(bool busy, IconData icon) => busy
      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
      : Icon(icon);

  Widget _button({required Key key, required bool busy, required IconData icon, required String text, VoidCallback? onTap, bool strong = false}) {
    final style = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size.fromHeight(50)),
      shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
    );
    final label = Text(text, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800));
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: strong
          ? FilledButton.icon(key: key, style: style, onPressed: busy ? null : onTap, icon: _busyIcon(busy, icon), label: label)
          : FilledButton.tonalIcon(key: key, style: style, onPressed: busy ? null : onTap, icon: _busyIcon(busy, icon), label: label),
    );
  }

  Widget _firmwareCard() {
    final fw = _fw;
    final avail = fw?['updateAvailable'] == true;
    final done = (fw?['done'] as num?)?.toInt();
    final total = (fw?['total'] as num?)?.toInt();
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (fw == null)
          _head(Icons.developer_board_rounded, kTeal, _t('กล่องควบคุม', 'Control box'),
              _t('กล่องดาวน์โหลดรุ่นใหม่เอง แล้วตรวจไฟล์ก่อนติดตั้ง', 'The box downloads and verifies the update itself'))
        else
          _head(
            Icons.developer_board_rounded,
            kTeal,
            _t('กล่องควบคุม', 'Control box'),
            '${_t('รุ่นในกล่อง', 'On the box')} ${fw['currentBuild']}'
            '${fw['latestBuild'] != null ? ' · ${_t('รุ่นล่าสุด', 'latest')} ${fw['latestBuild']}' : ''}',
            subKey: const Key('fw_versions'),
          ),
        if (fw != null && fw['latestBuild'] != null)
          _result(
            avail ? _t('มีรุ่นใหม่ให้ติดตั้ง', 'Update available') : _t('เป็นรุ่นล่าสุดแล้ว', 'Up to date'),
            good: !avail,
            key: const Key('fw_result'),
          ),
        if (done != null && total != null && total > 0) ...[
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(value: (done / total).clamp(0.0, 1.0), minHeight: 8),
          ),
          const SizedBox(height: 4),
          Text(_t('ดาวน์โหลดแล้ว ${(done * 100 / total).round()}% อย่าถอดไฟ', '${(done * 100 / total).round()}% downloaded. Keep power on.'),
              style: TextStyle(color: context.mutedColor, fontSize: 12.5)),
        ],
        if (_fwMsg != null) _result(_fwMsg!, good: false, key: const Key('fw_msg')),
        if (avail)
          _button(
            key: const Key('fw_install'),
            busy: _fwBusy,
            icon: AppIcons.download,
            text: _t('ติดตั้งรุ่นใหม่', 'Install update'),
            onTap: _fwInstall,
            strong: true,
          ),
        _button(
          key: const Key('fw_check'),
          busy: _fwBusy,
          icon: AppIcons.refreshCw,
          text: _t('ตรวจรุ่นของกล่อง', 'Check the box'),
          onTap: _fwCheck,
          strong: !avail,
        ),
      ]),
    );
  }

  Widget _appCard() {
    final info = _info;
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _head(AppIcons.smartphone, kWater, _t('แอปในมือถือ', 'Phone app'),
            '${_t('รุ่นที่ใช้อยู่', 'Installed')} $_version ($_build)', subKey: const Key('upd_current')),
        if (_checked && info == null)
          _result(
            _t('ตรวจไม่ได้ตอนนี้ (ไม่มีอินเทอร์เน็ต หรือยังไม่มีรุ่นที่เผยแพร่)', 'Could not check (offline or nothing published yet)'),
            good: false,
            key: const Key('upd_unknown'),
          ),
        if (info != null)
          _result(
            info.hasUpdate
                ? '${_t('มีรุ่นใหม่', 'New version')} ${info.latestVersion} (${info.latestBuild})'
                    '${info.notes.isEmpty ? '' : '\n${info.notes}'}'
                : _t('เป็นรุ่นล่าสุดแล้ว', 'You are up to date'),
            good: !info.hasUpdate,
            key: const Key('upd_result'),
          ),
        if (info?.hasUpdate == true)
          _button(
            key: const Key('upd_download'),
            busy: false,
            icon: AppIcons.download,
            text: _t('ดาวน์โหลดและติดตั้งทับ', 'Download and install'),
            onTap: _download,
            strong: true,
          ),
        _button(
          key: const Key('upd_check'),
          busy: _checking,
          icon: AppIcons.refreshCw,
          text: _t('ตรวจรุ่นของแอป', 'Check the app'),
          onTap: _check,
          strong: info?.hasUpdate != true,
        ),
        const SizedBox(height: 10),
        Text(
          _t('ติดตั้งทับได้เลย ข้อมูลเดิมไม่หาย ครั้งแรกมือถือจะถามอนุญาตติดตั้งจากเบราว์เซอร์',
              'Installs over the current app and keeps your data. Allow installs from your browser the first time.'),
          style: TextStyle(color: context.mutedColor, fontSize: 12.5, height: 1.45),
        ),
      ]),
    );
  }

  /// ทางสำรองสำหรับช่าง: เก็บพับไว้ ไม่ให้ผู้ใช้ทั่วไปสับสน
  Widget _manualCard() => Panel(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            key: const Key('ota_manual'),
            leading: const Icon(Icons.memory_rounded, color: kSoil),
            title: Text(_t('สำหรับช่าง: ส่งไฟล์ .bin เอง', 'Installers: send a .bin file'),
                style: TextStyle(color: context.titleColor, fontSize: 15, fontWeight: FontWeight.w800)),
            childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 14),
            children: [
              Text(
                _t('ใช้เมื่อกล่องไม่มีอินเทอร์เน็ต ต้องอยู่ Wi-Fi เดียวกับกล่อง',
                    'Use when the box has no internet. Stay on the same Wi-Fi as the box.'),
                style: TextStyle(color: context.mutedColor, fontSize: 13),
              ),
              _button(
                key: const Key('ota_pick'),
                busy: _uploading,
                icon: AppIcons.cable,
                text: _t('เลือกไฟล์ .bin', 'Pick a .bin file'),
                onTap: _pickAndFlash,
              ),
              if (_otaMsg != null) _result(_otaMsg!, good: _otaOk, key: const Key('ota_msg')),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => SubPage(
        title: _t('อัปเดต', 'Updates'),
        children: [
          _appCard(),
          const SizedBox(height: 14),
          _firmwareCard(),
          const SizedBox(height: 14),
          _manualCard(),
        ],
      );
}
