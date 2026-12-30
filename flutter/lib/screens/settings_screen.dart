import '../core/ui/app_icons.dart';
import 'package:flutter/material.dart';

import '../controllers/smart_farm_controller.dart';
import '../core/app_info.dart';
import '../core/localization/app_localizations.dart';
import '../models/app_settings.dart';
import '../models/controller_candidate.dart';
import '../pages/esp32_controller_page.dart';
import '../pages/farm_log_page.dart';
import '../pages/mist_page.dart';
import '../pages/box_wifi_lock_page.dart';
import '../pages/sensor_lab_page.dart';
import '../stores/settings_store.dart';
import '../stores/device_store.dart';
import '../stores/sensor_store.dart';
import '../settings_v2/settings_home.dart' show InstallerScreen;
import '../core/ui/farm_kit.dart';
import 'about_farm_screen.dart';
import 'notification_settings_page.dart';
import 'account_screen.dart';
import 'update_screen.dart';
import 'pair_controller_screen.dart';
import 'add_controller_screen.dart';
import '../services/box_link.dart';
import '../services/hybrid_box_client.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.store,
    required this.controller,
    this.link,
    this.asTab = false,
    this.devices,
    this.sensors,
  });

  final SettingsStore store;
  final SmartFarmController controller;

  /// เป็นแท็บล่าง: ไม่มีปุ่มย้อนกลับ หัวข้ออยู่ในรายการแบบแท็บอื่น
  final bool asTab;

  /// มีค่า = แสดงเมนู "สำหรับช่างติดตั้ง"
  final DeviceStore? devices;
  final SensorStore? sensors;

  /// เปิดจากฟาร์มของฉัน (ผูกกับบัญชี)
  final BoxLink? link;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  SettingsStore get _store => widget.store;
  late String _linkName = widget.link?.name ?? '';

  String _routeLabel(BuildContext context) {
    final c = widget.controller;
    if (!c.connected) {
      return c.boxRoute?.value == BoxRoute.connecting || c.requestInProgress
          ? context.l10n.text('กำลังเชื่อมต่อ…', 'Connecting…')
          : context.l10n.text('ติดต่อกล่องไม่ได้', 'Box unreachable');
    }
    return c.viaCloud
        ? context.l10n.text('เชื่อมต่อผ่านอินเทอร์เน็ต', 'Connected via internet')
        : context.l10n.text('เชื่อมต่อในบ้าน (Wi-Fi)', 'Connected at home (Wi-Fi)');
  }

  void _push(Widget page) =>
      Navigator.of(context).push<void>(MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    final list = AnimatedBuilder(
      animation: Listenable.merge([_store, widget.controller]),
      builder: (context, _) {
        final AppSettings settings = _store.settings;
        final c = widget.controller;
        final online = c.connected;
        final boxName = widget.link != null ? _linkName : settings.controllerName;
        String t(String th, String en) => context.l10n.text(th, en);
        return ListView(
          padding: EdgeInsets.fromLTRB(16, widget.asTab ? 18 : 6, 16, 110),
          children: [
            if (widget.asTab)
              PageHeader(
                useLogo: true,
                title: t('ตั้งค่า', 'Settings'),
                subtitle: settings.farmName.isEmpty
                    ? t('สวน กล่องควบคุม และแอป', 'Farm, control box and app')
                    : '${settings.farmName} · ${t('สวน กล่อง และแอป', 'farm, box and app')}',
              ),
            const SizedBox(height: 16),
            const AccountHeroCard(),
            SectionTitle(t('สวนและกล่องควบคุม', 'Farm and control box')),
            MenuGroup(children: [
              MenuRow(
                icon: Icons.park_rounded,
                color: kLeaf,
                title: t('ข้อมูลสวน', 'Farm information'),
                subtitle: settings.farmName,
                onTap: () => _editFarmName(settings.farmName),
              ),
              MenuRow(
                icon: Icons.developer_board_rounded,
                color: online ? kTeal : kRose,
                title: boxName.isEmpty ? t('กล่องควบคุม', 'Control box') : boxName,
                subtitle: widget.link != null
                    ? _routeLabel(context)
                    : settings.controllerConfigured
                        ? (settings.wifiName ?? t('ยังไม่ทราบเครือข่าย', 'Network unknown'))
                        : t('กดเพื่อเพิ่มกล่องควบคุม', 'Tap to add a controller'),
                badge: online ? t('ออนไลน์', 'Online') : t('ออฟไลน์', 'Offline'),
                badgeOn: online,
                onTap: () => _openController(settings),
              ),
              MenuRow(
                icon: Icons.badge_outlined,
                color: kBerry,
                title: t('ตั้งชื่อกล่องควบคุม', 'Rename the box'),
                subtitle: boxName,
                onTap: () => _editControllerName(boxName),
              ),
              MenuRow(
                icon: AppIcons.cloudDownload,
                color: kWater,
                title: t('อัปเดต', 'Updates'),
                subtitle: t('แอปและเฟิร์มแวร์กล่อง', 'App and box firmware'),
                last: true,
                onTap: () => _push(UpdateScreen(
                  controllerBaseUrl: settings.controllerBaseUrl,
                  box: c.http,
                )),
              ),
            ]),
            SectionTitle(t('การตั้งค่า', 'Settings')),
            MenuGroup(children: [
              MenuRow(
                icon: AppIcons.bellRing,
                color: kWater,
                title: t('การแจ้งเตือน', 'Notifications'),
                subtitle: t('เตือนเมื่อกล่องหลุด น้ำหมด หรือหยุดฉุกเฉิน', 'Box offline, tank empty, emergency stop'),
                badge: settings.notificationsEnabled ? t('เปิด', 'On') : t('ปิด', 'Off'),
                badgeOn: settings.notificationsEnabled,
                onTap: () => _push(NotificationSettingsPage(store: _store)),
              ),
              MenuRow(
                icon: AppIcons.languages,
                color: kBerry,
                title: t('ภาษา', 'Language'),
                subtitle: settings.languageCode == 'th' ? 'ภาษาไทย' : 'English',
                onTap: () => _selectLanguage(settings.languageCode),
              ),
              MenuRow(
                icon: Icons.palette_outlined,
                color: kSun,
                title: t('ธีมสี', 'Theme'),
                subtitle: _themeLabel(context, settings.themeMode),
                onTap: () => _selectTheme(settings.themeMode),
              ),
              MenuRow(
                icon: AppIcons.clock,
                color: kTeal,
                title: t('วันที่และเวลา', 'Date and time'),
                subtitle: settings.useAutomaticTime
                    ? t('อัตโนมัติจากโทรศัพท์', 'Automatic from phone')
                    : t('กำหนดเอง', 'Set manually'),
                last: true,
                trailing: Switch.adaptive(
                  value: settings.useAutomaticTime,
                  onChanged: (v) => _store.setAutomaticTime(v),
                ),
                onTap: () => _store.setAutomaticTime(!settings.useAutomaticTime),
              ),
            ]),
            SectionTitle(t('เครื่องมือ', 'Tools')),
            MenuGroup(children: [
              MenuRow(
                icon: AppIcons.cloudFog,
                color: kTeal,
                title: t('โหมดพ่นหมอก', 'Misting mode'),
                subtitle: t('พ่นเองเมื่อร้อนและแห้ง งดเมื่อชื้นหรือฝนใกล้มา', 'Sprays when hot and dry'),
                onTap: () => _push(MistPage(controller: c)),
              ),
              MenuRow(
                icon: AppIcons.activity,
                color: kSun,
                title: t('ทดสอบเซ็นเซอร์', 'Sensor test'),
                subtitle: t('ค่าสดและคาลิเบรต ดิน ระดับน้ำ แสง แรงดัน', 'Live values and calibration'),
                onTap: () => _push(SensorLabPage(controller: c)),
              ),
              MenuRow(
                icon: AppIcons.lock,
                color: kForest,
                title: t('ล็อก Wi-Fi ของกล่อง', 'Lock the box Wi-Fi'),
                subtitle: t('กันคนอื่นต่อเข้ากล่องของคุณ', 'Keep others off your box'),
                onTap: () => _push(BoxWifiLockPage(controller: c)),
              ),
              MenuRow(
                icon: AppIcons.database,
                color: kSoil,
                title: t('ข้อมูลฟาร์มสำหรับ AI', 'Farm data for AI'),
                subtitle: t('บันทึกทุก 10 นาที ดาวน์โหลดเป็น CSV', 'Logged every 10 min, CSV download'),
                last: widget.devices == null || widget.sensors == null,
                onTap: () => _push(FarmLogPage(controller: c)),
              ),
              if (widget.devices != null && widget.sensors != null)
                MenuRow(
                  icon: Icons.build_rounded,
                  color: kForest,
                  title: t('สำหรับช่างติดตั้ง', 'For installers'),
                  subtitle: t('ช่องรีเลย์ เซ็นเซอร์ และ AI คิดสด', 'Relays, sensors and live AI'),
                  last: true,
                  onTap: () => _push(InstallerScreen(
                    controller: c,
                    devices: widget.devices!,
                    sensors: widget.sensors!,
                  )),
                ),
            ]),
            SectionTitle(t('ช่วยเหลือ', 'Help')),
            MenuGroup(children: [
              MenuRow(
                icon: Icons.info_rounded,
                color: kLeaf,
                title: t('เกี่ยวกับแอปนี้', 'About this app'),
                subtitle: 'v${AppInfo.version} (${AppInfo.buildNumber})',
                last: true,
                onTap: () => _push(const AboutFarmScreen()),
              ),
            ]),
          ],
        );
      },
    );
    if (widget.asTab) {
      return Scaffold(backgroundColor: Colors.transparent, body: SafeArea(child: list));
    }
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AppBackground(
        child: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 16, 0),
              child: Row(children: [
                IconButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: Icon(AppIcons.arrowLeft, color: context.titleColor),
                ),
                Text(context.l10n.text('ตั้งค่า', 'Settings'),
                    style: TextStyle(color: context.titleColor, fontSize: 22, fontWeight: FontWeight.w900)),
              ]),
            ),
            Expanded(child: list),
          ]),
        ),
      ),
    );
  }

  Future<void> _openController(AppSettings settings) async {
    if (widget.link != null) {
      // เส้นทางจัดการเองทั้งหมด ไม่มี URL ให้ตั้ง/บันทึก
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => Esp32ControllerPage(
            controller: widget.controller,
            autoConnectOnOpen: false,
            onBaseUrlChanged: (_) {},
            onConnectionChanged: (_) {},
            onAutoReconnectChanged: (_) {},
            onConfigureController: _changeBoxWifi,
          ),
        ),
      );
      return;
    }
    widget.controller.setBaseUrl(settings.controllerBaseUrl);

    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (pageContext) => Esp32ControllerPage(
          controller: widget.controller,
          autoConnectOnOpen:
              settings.controllerConfigured && settings.controllerAutoReconnect,
          onBaseUrlChanged: _store.setControllerBaseUrl,
          onConnectionChanged: _store.setControllerOnline,
          onAutoReconnectChanged: _store.setControllerAutoReconnect,
          onConfigureController: () => _configureController(settings),
        ),
      ),
    );

    if (!mounted || !widget.controller.connected) return;

    await _store.saveRealController(
      controllerId: widget.controller.deviceId ?? 'controller',
      controllerName: 'กล่องควบคุมฟาร์ม',
      wifiName: widget.controller.accessPointSsid ?? 'เครือข่ายกล่องควบคุม',
    );
  }

  /// เปลี่ยน Wi-Fi ของกล่องที่ผูกบัญชีแล้ว: ใช้ขั้นตอนเพิ่มกล่องแบบใหม่ (เชื่อม Wi-Fi กล่องให้เอง)
  Future<void> _changeBoxWifi() async {
    final result = await Navigator.of(context).push<AddedController>(
      MaterialPageRoute(builder: (_) => const AddControllerScreen()),
    );
    if (!mounted || result == null) return;
    await _store.saveRealController(
      controllerId: result.deviceId,
      controllerName: result.name,
      wifiName: result.wifiName,
      controllerBaseUrl: result.stationIp.isEmpty ? null : 'http://${result.stationIp}',
    );
    if (!mounted) return;
    if (result.name.isNotEmpty) setState(() => _linkName = result.name);
    // กล่องรีสตาร์ต Wi-Fi -> ให้แอปหาเส้นทางใหม่
    await widget.controller.connect();
  }

  Future<void> _configureController(AppSettings settings) async {
    final PairingResult? result = await Navigator.of(context)
        .push<PairingResult>(
          MaterialPageRoute<PairingResult>(
            builder: (pageContext) =>
                PairControllerScreen(languageCode: settings.languageCode),
          ),
        );

    if (!mounted || result == null) {
      return;
    }

    await _store.saveRealController(
      controllerId: result.controllerId,
      controllerName: result.controllerName,
      wifiName: result.wifiName,
      controllerBaseUrl: result.stationBaseUrl,
    );

    widget.controller.disconnect();
    widget.controller.setBaseUrl(result.stationBaseUrl);
    await _store.setControllerBaseUrl(result.stationBaseUrl);
  }

  Future<void> _editControllerName(String currentName) async {
    final String? result = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return _FarmNameDialog(
          initialName: currentName,
          title: context.l10n.text('ตั้งชื่อกล่องควบคุม', 'Name controller'),
          hintText: context.l10n.text(
            'เช่น กล่องโรงเรือน 1',
            'For example: Greenhouse controller 1',
          ),
        );
      },
    );

    if (!mounted || result == null) return;
    final rename = widget.link?.rename;
    if (rename != null) {
      final name = result.trim();
      if (name.isEmpty) return;
      try {
        await rename(name); // ชื่อเดียวกับการ์ดในฟาร์มของฉัน
        if (!mounted) return;
        setState(() => _linkName = name);
      } catch (_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.l10n.text(
                'เปลี่ยนชื่อไม่สำเร็จ ตรวจอินเทอร์เน็ตแล้วลองอีกครั้ง',
                'Could not rename. Check the internet and try again.',
              ),
            ),
          ),
        );
        return;
      }
    }
    await _store.updateControllerName(result);
  }

  Future<void> _editFarmName(String currentName) async {
    final String? result = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return _FarmNameDialog(initialName: currentName);
      },
    );

    if (!mounted || result == null) {
      return;
    }

    await _store.updateFarmName(result);
  }

  Future<void> _selectTheme(AppThemeMode currentMode) async {
    final AppThemeMode? result = await showModalBottomSheet<AppThemeMode>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        return SafeArea(
          child: RadioGroup<AppThemeMode>(
            groupValue: currentMode,
            onChanged: (value) {
              if (value != null) {
                Navigator.of(sheetContext).pop(value);
              }
            },
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: const Icon(Icons.settings_suggest_outlined),
                  title: Text(sheetContext.l10n.text('ตามระบบ', 'System')),
                  trailing: const Radio<AppThemeMode>(
                    value: AppThemeMode.system,
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.light_mode_outlined),
                  title: Text(
                    sheetContext.l10n.text('โหมดสว่าง', 'Light mode'),
                  ),
                  trailing: const Radio<AppThemeMode>(
                    value: AppThemeMode.light,
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.dark_mode_outlined),
                  title: Text(sheetContext.l10n.text('โหมดมืด', 'Dark mode')),
                  trailing: const Radio<AppThemeMode>(value: AppThemeMode.dark),
                ),
                SizedBox(height: 10),
              ],
            ),
          ),
        );
      },
    );

    if (result != null) {
      await _store.setThemeMode(result);
    }
  }

  Future<void> _selectLanguage(String currentLanguage) async {
    final String? result = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        return SafeArea(
          child: RadioGroup<String>(
            groupValue: currentLanguage,
            onChanged: (value) {
              if (value != null) {
                Navigator.of(sheetContext).pop(value);
              }
            },
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: const [
                ListTile(
                  leading: Icon(AppIcons.languages),
                  title: Text('ภาษาไทย'),
                  trailing: Radio<String>(value: 'th'),
                ),
                ListTile(
                  leading: Icon(Icons.language_rounded),
                  title: Text('English'),
                  trailing: Radio<String>(value: 'en'),
                ),
                SizedBox(height: 10),
              ],
            ),
          ),
        );
      },
    );

    if (result != null) {
      await _store.setLanguage(result);
    }
  }

  static String _themeLabel(BuildContext context, AppThemeMode mode) {
    switch (mode) {
      case AppThemeMode.system:
        return context.l10n.text('ตามการตั้งค่าของอุปกรณ์', 'Follow system');
      case AppThemeMode.light:
        return context.l10n.text('โหมดสว่าง', 'Light mode');
      case AppThemeMode.dark:
        return context.l10n.text('โหมดมืด', 'Dark mode');
    }
  }
}

class _FarmNameDialog extends StatefulWidget {
  const _FarmNameDialog({required this.initialName, this.title, this.hintText});

  final String initialName;
  final String? title;
  final String? hintText;

  @override
  State<_FarmNameDialog> createState() => _FarmNameDialogState();
}

class _FarmNameDialogState extends State<_FarmNameDialog> {
  late final TextEditingController _controller;
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() {
    final bool valid = _formKey.currentState?.validate() ?? false;

    if (!valid) {
      return;
    }

    Navigator.of(context).pop(_controller.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        widget.title ?? context.l10n.text('ชื่อสวน', 'Farm name'),
        style: const TextStyle(fontWeight: FontWeight.w900),
      ),
      content: Form(
        key: _formKey,
        child: TextFormField(
          controller: _controller,
          autofocus: true,
          maxLength: 40,
          textInputAction: TextInputAction.done,
          decoration: InputDecoration(
            labelText: context.l10n.text('ชื่อสวน', 'Farm name'),
            hintText:
                widget.hintText ??
                context.l10n.text(
                  'เช่น สวนทุเรียน RTPM',
                  'For example, RTPM Durian Farm',
                ),
            border: const OutlineInputBorder(),
          ),
          validator: (value) {
            final String name = value?.trim() ?? '';

            if (name.isEmpty) {
              return context.l10n.text(
                'กรุณากรอกชื่อสวน',
                'Please enter a farm name',
              );
            }

            return null;
          },
          onFieldSubmitted: (_) => _save(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.l10n.text('ยกเลิก', 'Cancel')),
        ),
        FilledButton(
          onPressed: _save,
          child: Text(context.l10n.text('บันทึก', 'Save')),
        ),
      ],
    );
  }
}

