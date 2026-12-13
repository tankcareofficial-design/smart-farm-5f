import '../core/ui/app_icons.dart';
import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../controllers/smart_farm_controller.dart';
import '../core/localization/app_localizations.dart';
import '../services/esp32_http_service.dart';
import '../services/farm_log_service.dart';

/// ข้อมูลฟาร์มที่กล่องบันทึกไว้ทุก 10 นาที ใช้เทรน AI รดน้ำ
class FarmLogPage extends StatefulWidget {
  const FarmLogPage({super.key, required this.controller, this.service});

  final SmartFarmController controller;

  /// inject ในเทสต์
  final FarmLogService? service;

  @override
  State<FarmLogPage> createState() => _FarmLogPageState();
}

class _FarmLogPageState extends State<FarmLogPage> {
  late final FarmLogService _svc =
      widget.service ?? FarmLogService(widget.controller.http);
  FarmLogInfo? _info;
  String? _error;
  bool _loading = true;
  double? _progress;

  String _t(String th, String en) => context.l10n.text(th, en);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final info = await _svc.info();
      if (!mounted) return;
      setState(() => _info = info);
    } on Esp32HttpException catch (e) {
      if (!mounted) return;
      setState(
        () => _error = e.statusCode == 404
            ? _t(
                'กล่องยังไม่รองรับ อัปเดตเฟิร์มแวร์กล่องเป็นรุ่นล่าสุดก่อน',
                'The box does not support this yet. Update its firmware first.',
              )
            : _t(
                'ติดต่อกล่องไม่ได้ ตรวจว่ากล่องเปิดอยู่และมีสัญญาณ',
                'Cannot reach the box. Check that it is on and connected.',
              ),
      );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _download() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _progress = 0);
    try {
      final csv = await _svc.download(
        progress: (done, total) {
          if (!mounted || total <= 0) return;
          setState(() => _progress = (done / total).clamp(0.0, 1.0));
        },
      );
      if (!mounted) return;
      setState(() => _progress = null);
      if (csv.trim().isEmpty) {
        messenger.showSnackBar(
          SnackBar(content: Text(_t('ยังไม่มีข้อมูล', 'No data yet'))),
        );
        return;
      }
      final now = DateTime.now();
      final stamp =
          '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
      final saved = await FilePicker.saveFile(
        fileName: 'smartfarm-log-$stamp.csv',
        bytes: Uint8List.fromList(utf8.encode(csv)),
      );
      if (!mounted || saved == null) return;
      messenger.showSnackBar(
        SnackBar(content: Text(_t('บันทึกไฟล์แล้ว', 'File saved'))),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _progress = null);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            _t(
              'ดาวน์โหลดไม่สำเร็จ ลองอีกครั้ง',
              'Download failed. Please try again.',
            ),
          ),
        ),
      );
    }
  }

  Future<void> _clear() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(_t('ล้างข้อมูลที่บันทึกไว้?', 'Clear recorded data?')),
        content: Text(
          _t(
            'ข้อมูลทั้งหมดในกล่องจะถูกลบและกู้คืนไม่ได้ ควรดาวน์โหลดเก็บไว้ก่อน',
            'All data in the box will be deleted permanently. Download it first.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(_t('ยกเลิก', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(_t('ลบข้อมูล', 'Delete')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await _svc.clear();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_t('ลบไม่สำเร็จ', 'Could not delete'))),
      );
      return;
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final info = _info;
    final theme = Theme.of(context);
    final days = info?.approxDays ?? 0;
    final kb = info == null ? 0 : (info.bytes + info.oldBytes) / 1024;
    return Scaffold(
      appBar: AppBar(title: Text(_t('ข้อมูลฟาร์มสำหรับ AI', 'Farm data for AI'))),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              _t(
                'กล่องบันทึกอุณหภูมิ ความชื้น ความชื้นดิน VPD และเวลาที่รีเลย์แต่ละช่องทำงาน ทุก 10 นาที เก็บในกล่องเอง ไม่ใช้อินเทอร์เน็ต ข้อมูลนี้ใช้สอน AI ให้รดน้ำได้เหมาะกับฟาร์มของคุณ ควรเก็บอย่างน้อย 2–4 สัปดาห์',
                'The box records temperature, humidity, soil moisture, VPD and relay run time every 10 minutes, stored in the box itself. It is used to train the watering AI for your farm. Collect at least 2–4 weeks.',
              ),
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _error != null
                    ? Text(_error!)
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                info!.available
                                    ? Icons.fiber_manual_record_rounded
                                    : AppIcons.circleAlert,
                                color: info.available
                                    ? theme.colorScheme.primary
                                    : theme.colorScheme.error,
                                size: 16,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                info.available
                                    ? _t('กำลังบันทึกทุก 10 นาที', 'Recording every 10 minutes')
                                    : _t('บันทึกไม่ได้ (${info.error})', 'Not recording (${info.error})'),
                                style: theme.textTheme.titleSmall,
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Text(
                            _t(
                              'เก็บแล้วประมาณ ${days.toStringAsFixed(days < 10 ? 1 : 0)} วัน • ${kb.toStringAsFixed(0)} KB',
                              'About ${days.toStringAsFixed(days < 10 ? 1 : 0)} days • ${kb.toStringAsFixed(0)} KB',
                            ),
                          ),
                          if (_progress != null) ...[
                            const SizedBox(height: 12),
                            LinearProgressIndicator(value: _progress),
                          ],
                        ],
                      ),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _loading || _error != null || _progress != null
                  ? null
                  : _download,
              icon: const Icon(AppIcons.download),
              label: Text(_t('ดาวน์โหลดไฟล์ CSV', 'Download CSV')),
            ),
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: _loading || _error != null || _progress != null
                  ? null
                  : _clear,
              icon: const Icon(AppIcons.trash2),
              label: Text(_t('ล้างข้อมูลในกล่อง', 'Clear data in the box')),
            ),
          ],
        ),
      ),
    );
  }
}
