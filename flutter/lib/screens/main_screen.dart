import 'dart:async';

import 'package:flutter/material.dart';

import '../core/localization/app_localizations.dart';
import '../controllers/smart_farm_controller.dart';
import '../services/box_link.dart';
import '../services/cloud_tunnel.dart';
import '../services/esp32_http_service.dart';
import '../services/hybrid_box_client.dart';
import '../stores/device_store.dart';
import '../stores/settings_store.dart';
import '../stores/sensor_store.dart';
import 'dashboard_screen.dart';
import 'devices_screen.dart';
import 'sensor_screen.dart';
import 'settings_screen.dart';

class MainScreen extends StatefulWidget {
  const MainScreen({super.key, required this.settingsStore, this.link});

  final SettingsStore settingsStore;

  /// เปิดจากฟาร์มของฉัน: แอปเลือกเส้นทางในบ้าน/ผ่านอินเทอร์เน็ตเอง
  /// null = โหมดในบ้านล้วน (สำรองไว้ใช้เมื่อไม่มีบริการบัญชี)
  final BoxLink? link;

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  int selectedIndex = 0;
  late final SmartFarmController farmController;
  late final DeviceStore deviceStore;
  final SensorStore sensorStore = SensorStore();

  @override
  void initState() {
    super.initState();
    final settings = widget.settingsStore.settings;
    final link = widget.link;
    if (link == null) {
      farmController = SmartFarmController(
        languageCode: settings.languageCode,
        initialBaseUrl: settings.controllerBaseUrl,
      );
    } else {
      final transport = link.transport;
      final client = HybridBoxClient(
        localBases: link.localBases,
        expectedDeviceId: link.deviceId,
        cloud: transport == null
            ? null
            : CloudTunnelClient(transport, markLive: link.markLive),
      );
      farmController = SmartFarmController(
        languageCode: settings.languageCode,
        initialBaseUrl: 'http://box',
        // เวลารวม: ลองในบ้าน (สูงสุด ~4 วิ) แล้วผ่านอินเทอร์เน็ต (สูงสุด ~25 วิ)
        httpService: Esp32HttpService(
          baseUrl: 'http://box',
          client: client,
          timeout: const Duration(seconds: 35),
        ),
        boxRoute: client.route,
      );
    }
    deviceStore = DeviceStore(controller: farmController);
    sensorStore.start();
    if (link != null ||
        (settings.controllerConfigured && settings.controllerAutoReconnect)) {
      unawaited(farmController.connect());
    }
  }

  @override
  void dispose() {
    deviceStore.dispose();
    farmController.dispose();
    sensorStore.dispose();
    super.dispose();
  }

  void _selectPage(int index) {
    setState(() => selectedIndex = index);
    if (index == 1 && farmController.connected) {
      unawaited(farmController.refreshClock());
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final pages = <Widget>[
      DashboardScreen(
        store: deviceStore,
        sensorStore: sensorStore,
        controller: farmController,
        onNavigate: _selectPage,
        settingsStore: widget.settingsStore,
      ),
      DevicesScreen(
        store: deviceStore,
        sensorStore: sensorStore,
        controller: farmController,
      ),
      SensorScreen(store: sensorStore, controller: farmController),
      SettingsScreen(
        store: widget.settingsStore,
        controller: farmController,
        link: widget.link,
      ),
    ];

    return Scaffold(
      body: IndexedStack(index: selectedIndex, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: selectedIndex,
        onDestinationSelected: _selectPage,
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.dashboard_outlined),
            selectedIcon: const Icon(Icons.dashboard_rounded),
            label: l10n.text('หน้าหลัก', 'Dashboard'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.power_outlined),
            selectedIcon: const Icon(Icons.power_rounded),
            label: l10n.text('อุปกรณ์', 'Devices'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.sensors_outlined),
            selectedIcon: const Icon(Icons.sensors_rounded),
            label: l10n.text('เซ็นเซอร์', 'Sensors'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.settings_outlined),
            selectedIcon: const Icon(Icons.settings_rounded),
            label: l10n.text('ตั้งค่า', 'Settings'),
          ),
        ],
      ),
    );
  }
}
