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
                        icon: const Icon(Icons.system_update_rounded),
                        label: Text(_t('ตรวจสอบอัปเดต', 'Check for update')),
                      ),
                      if (info?.hasUpdate == true)
                        OutlinedButton.icon(
                          key: const Key('upd_download'),
                          onPressed: _download,
                          icon: const Icon(Icons.download_rounded),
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
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _t(
                      'อัปเดตเฟิร์มแวร์กล่อง (OTA)',
                      'Controller firmware (OTA)',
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
