import '../core/ui/app_icons.dart';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/localization/app_localizations.dart';
import '../services/update_service.dart';

/// อัปเดตแอป (ติดตั้งทับ) และอัปเดตเฟิร์มแวร์ ESP32 ผ่าน OTA
class UpdateScreen extends StatefulWidget {
  const UpdateScreen({
    super.key,
    required this.controllerBaseUrl,
    this.service,
  });

  final String controllerBaseUrl;
  final UpdateService? service;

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
      case 'unauthorized':
        return _t('รหัสสำหรับอัปเดตไม่ถูกต้อง', 'Invalid OTA key');
      case 'sha256_mismatch':
        return _t(
          'ไฟล์เฟิร์มแวร์ไม่ตรงค่าตรวจสอบ ยกเลิกแล้ว (เฟิร์มแวร์เดิมยังอยู่)',
          'Firmware checksum mismatch - cancelled, old firmware kept',
        );
      case 'network':
        return _t('ต่อกล่องไม่ได้', 'Cannot reach the controller');
      default:
        if (code.startsWith('manifest_http_404')) {
          return _t(
            'ยังไม่มีรุ่นเฟิร์มแวร์ที่เผยแพร่',
            'No firmware release yet',
          );
        }
        return '${_t('ผิดพลาด', 'Error')}: $code';
    }
  }

  Future<void> _poll({required bool untilIdle}) async {
    for (var i = 0; i < 400 && mounted; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      final st = await _svc.otaStatus(widget.controllerBaseUrl);
      if (!mounted) return;
      if (st == null) {
        // กล่องกำลังรีสตาร์ต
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
    final err = await _svc.otaStartCheck(widget.controllerBaseUrl);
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
    final err = await _svc.otaStartInstall(widget.controllerBaseUrl);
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

  Widget _firmwareCard() {
    final fw = _fw;
    final avail = fw?['updateAvailable'] == true;
    final done = (fw?['done'] as num?)?.toInt();
    final total = (fw?['total'] as num?)?.toInt();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _t('เฟิร์มแวร์กล่อง (ออนไลน์)', 'Controller firmware (online)'),
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Text(
              _t(
                'กล่องต้องต่อ Wi-Fi ที่มีอินเทอร์เน็ต แล้วมันจะดาวน์โหลดรุ่นใหม่เอง (ตรวจ SHA-256 ก่อนเขียน)',
                'The controller must be on a Wi-Fi with internet; it downloads the new build itself (SHA-256 verified).',
              ),
            ),
            if (fw != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '${_t('รุ่นในกล่อง', 'On controller')}: build ${fw['currentBuild']}'
                  '${fw['latestBuild'] != null ? '  •  ${_t('รุ่นล่าสุด', 'Latest')}: build ${fw['latestBuild']}' : ''}',
                  key: const Key('fw_versions'),
                ),
              ),
            if (fw != null && fw['latestBuild'] != null)
              Text(
                avail
                    ? _t('มีรุ่นใหม่', 'Update available')
                    : _t('เป็นรุ่นล่าสุดแล้ว', 'Up to date'),
                key: const Key('fw_result'),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            if (done != null && total != null && total > 0)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: LinearProgressIndicator(value: done / total),
              ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: [
                FilledButton.icon(
                  key: const Key('fw_check'),
                  onPressed: _fwBusy ? null : _fwCheck,
                  icon: const Icon(Icons.cloud_sync_rounded),
                  label: Text(_t('ตรวจสอบเฟิร์มแวร์ออนไลน์', 'Check online')),
                ),
                if (avail)
                  OutlinedButton.icon(
                    key: const Key('fw_install'),
                    onPressed: _fwBusy ? null : _fwInstall,
                    icon: const Icon(Icons.system_update_alt_rounded),
                    label: Text(_t('อัปเดตออนไลน์', 'Install update')),
                  ),
              ],
            ),
            if (_fwMsg != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  _fwMsg!,
                  key: const Key('fw_msg'),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final info = _info;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _t('อัปเดต', 'Updates'),
          style: const TextStyle(fontWeight: FontWeight.w900),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _t('อัปเดตแอป', 'App update'),
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${_t('เวอร์ชันที่ติดตั้ง', 'Installed')}: $_version+$_build',
                    key: const Key('upd_current'),
                  ),
                  if (_checked && info == null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        _t(
                          'ตรวจสอบไม่ได้ (ไม่มีอินเทอร์เน็ตหรือยังไม่มีรุ่นใหม่ที่เผยแพร่)',
                          'Could not check (offline or no release published)',
                        ),
                        key: const Key('upd_unknown'),
                      ),
                    ),
                  if (info != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        info.hasUpdate
                            ? '${_t('มีรุ่นใหม่', 'New version')}: ${info.latestVersion}+${info.latestBuild}'
                            : _t('เป็นรุ่นล่าสุดแล้ว', 'You are up to date'),
                        key: const Key('upd_result'),
                      ),
                    ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    children: [
                      FilledButton.icon(
                        key: const Key('upd_check'),
                        onPressed: _checking ? null : _check,
                        icon: const Icon(AppIcons.cloudDownload),
                        label: Text(_t('ตรวจสอบอัปเดต', 'Check for update')),
                      ),
                      if (info?.hasUpdate == true)
                        OutlinedButton.icon(
                          key: const Key('upd_download'),
                          onPressed: _download,
                          icon: const Icon(AppIcons.download),
                          label: Text(
                            _t('ดาวน์โหลดและติดตั้งทับ', 'Download & install'),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _t(
                      'ติดตั้งทับได้โดยไม่ต้องลบแอปเดิม ข้อมูลในเครื่องยังอยู่ (ต้องเปิดอนุญาตติดตั้งจากเบราว์เซอร์ครั้งแรก)',
                      'Installs over the existing app and keeps your data (allow installs from your browser the first time).',
                    ),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          _firmwareCard(),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _t(
                      'ทางสำรอง: อัปโหลดไฟล์ .bin เอง',
                      'Fallback: upload a .bin file',
                    ),
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _t(
                      'ดาวน์โหลดไฟล์ .bin ของเฟิร์มแวร์ไว้ในมือถือก่อน แล้วต่อ Wi-Fi ของกล่อง เลือกไฟล์เพื่ออัปโหลด',
                      'Download the firmware .bin to your phone first, join the controller Wi-Fi, then pick the file.',
                    ),
                  ),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    key: const Key('ota_pick'),
                    onPressed: _uploading ? null : _pickAndFlash,
                    icon: _uploading
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.memory_rounded),
                    label: Text(
                      _t('เลือกไฟล์ .bin และอัปเดต', 'Pick .bin and update'),
                    ),
                  ),
                  if (_otaMsg != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(
                        _otaMsg!,
                        key: const Key('ota_msg'),
                        style: TextStyle(
                          color: _otaOk
                              ? const Color(0xFF2E7D32)
                              : const Color(0xFFD32F2F),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
