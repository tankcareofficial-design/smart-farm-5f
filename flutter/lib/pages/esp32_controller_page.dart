import '../core/ui/app_icons.dart';
import 'package:flutter/material.dart';

import '../controllers/smart_farm_controller.dart';
import '../core/app_info.dart';
import '../core/localization/app_localizations.dart';
import '../services/hybrid_box_client.dart';

class Esp32ControllerPage extends StatefulWidget {
  const Esp32ControllerPage({
    required this.controller,
    required this.autoConnectOnOpen,
    required this.onBaseUrlChanged,
    required this.onConnectionChanged,
    required this.onAutoReconnectChanged,
    this.onConfigureController,
    super.key,
  });

  final SmartFarmController controller;
  final bool autoConnectOnOpen;
  final ValueChanged<String> onBaseUrlChanged;
  final ValueChanged<bool> onConnectionChanged;
  final ValueChanged<bool> onAutoReconnectChanged;
  final Future<void> Function()? onConfigureController;

  @override
  State<Esp32ControllerPage> createState() => _Esp32ControllerPageState();
}

class _Esp32ControllerPageState extends State<Esp32ControllerPage> {
  late bool _autoConnectOnOpen;

  SmartFarmController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    _autoConnectOnOpen = widget.autoConnectOnOpen;
    // เปิดจากฟาร์มของฉัน: MainScreen เชื่อมต่อไว้แล้ว และเลือกเส้นทางเอง
    if (_autoConnectOnOpen && !controller.managedLink) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted || controller.connected || controller.requestInProgress) {
          return;
        }
        await controller.connect();
        if (!mounted) return;
        widget.onConnectionChanged(controller.connected);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final bool connected = controller.connected;
        final bool managed = controller.managedLink;
        return Scaffold(
          appBar: AppBar(
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(context.l10n.text('กล่องควบคุม', 'Control box')),
                Text(
                  '${AppInfo.version} • ${AppInfo.edition}',
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
          body: RefreshIndicator(
            onRefresh: connected ? controller.refreshNow : () async {},
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
              children: <Widget>[
                _ConnectionHero(controller: controller),
                const SizedBox(height: 12),
                if (managed) ...<Widget>[
                  if (!connected) ...<Widget>[
                    FilledButton.icon(
                      onPressed: controller.requestInProgress
                          ? null
                          : controller.connect,
                      icon: const Icon(AppIcons.refreshCw),
                      label: Text(context.l10n.text('ลองอีกครั้ง', 'Try again')),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (controller.hasDeviceData) ...<Widget>[
                    _DeviceInfoCard(controller: controller),
                    const SizedBox(height: 12),
                  ],
                  _NetworkSetupEntry(
                    managed: true,
                    onTap: widget.onConfigureController,
                  ),
                  const SizedBox(height: 12),
                  _AdvancedEntry(
                    managed: true,
                    onTap: () => Navigator.of(context).push<void>(
                      MaterialPageRoute<void>(
                        builder: (_) => _ControllerAdvancedPage(
                          controller: controller,
                          initialAutoReconnect: true,
                          onBaseUrlChanged: widget.onBaseUrlChanged,
                          onAutoReconnectChanged: widget.onAutoReconnectChanged,
                        ),
                      ),
                    ),
                  ),
                ] else if (!connected)
                  _StandaloneSetupCard(
                    busy: controller.requestInProgress,
                    autoConnect: _autoConnectOnOpen,
                    onConfigure: widget.onConfigureController,
                    onAutoConnectChanged: (bool value) {
                      setState(() => _autoConnectOnOpen = value);
                      widget.onAutoReconnectChanged(value);
                    },
                    onConnect: () async {
                      await controller.connect();
                      if (!mounted) return;
                      widget.onConnectionChanged(controller.connected);
                    },
                  )
                else ...<Widget>[
                  _DeviceInfoCard(controller: controller),
                  const SizedBox(height: 12),
                  _NetworkSetupEntry(
                    managed: false,
                    onTap: widget.onConfigureController,
                  ),
                  const SizedBox(height: 12),
                  _AdvancedEntry(
                    managed: false,
                    onTap: () => Navigator.of(context).push<void>(
                      MaterialPageRoute<void>(
                        builder: (_) => _ControllerAdvancedPage(
                          controller: controller,
                          initialAutoReconnect: _autoConnectOnOpen,
                          onBaseUrlChanged: widget.onBaseUrlChanged,
                          onAutoReconnectChanged: (bool value) {
                            setState(() => _autoConnectOnOpen = value);
                            widget.onAutoReconnectChanged(value);
                          },
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: controller.requestInProgress
                        ? null
                        : () {
                            controller.disconnect();
                            widget.onConnectionChanged(false);
                          },
                    icon: const Icon(AppIcons.unlink),
                    label: Text(
                      context.l10n.text('ตัดการเชื่อมต่อ', 'Disconnect'),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ConnectionHero extends StatelessWidget {
  const _ConnectionHero({required this.controller});
  final SmartFarmController controller;

  @override
  Widget build(BuildContext context) {
    final bool connected = controller.connected;
    final BoxRoute? route = controller.boxRoute?.value;
    final bool cloud = route == BoxRoute.cloud;
    final Color color = connected ? Colors.green : Colors.orange;
    final String title;
    if (route == null) {
      title = connected
          ? context.l10n.text('เชื่อมต่อแล้ว', 'Connected')
          : context.l10n.text('ยังไม่ได้เชื่อมต่อ', 'Not connected');
    } else if (!connected) {
      title = route == BoxRoute.connecting || controller.requestInProgress
          ? context.l10n.text('กำลังเชื่อมต่อ…', 'Connecting…')
          : context.l10n.text('ติดต่อกล่องไม่ได้', 'Box unreachable');
    } else {
      title = cloud
          ? context.l10n.text('ผ่านอินเทอร์เน็ต', 'Via internet')
          : context.l10n.text('ในบ้าน (Wi-Fi เดียวกัน)', 'At home (same Wi-Fi)');
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Row(
          children: <Widget>[
            Container(
              width: 54,
              height: 54,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Icon(
                !connected
                    ? AppIcons.wifiOff
                    : cloud
                    ? Icons.cloud_done_rounded
                    : AppIcons.wifi,
                color: color,
                size: 30,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(controller.status),
                ],
              ),
            ),
            if (controller.requestInProgress)
              const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
          ],
        ),
      ),
    );
  }
}

class _StandaloneSetupCard extends StatelessWidget {
  const _StandaloneSetupCard({
    required this.busy,
    required this.autoConnect,
    required this.onConfigure,
    required this.onAutoConnectChanged,
    required this.onConnect,
  });

  final bool busy;
  final bool autoConnect;
  final Future<void> Function()? onConfigure;
  final ValueChanged<bool> onAutoConnectChanged;
  final Future<void> Function() onConnect;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              context.l10n.text('ตั้งค่าแบบ Standalone', 'Standalone setup'),
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 6),
            Text(
              context.l10n.text(
                'เชื่อมต่อมือถือกับ Wi-Fi ของกล่องควบคุมก่อน แล้วจึงกดเชื่อมต่อกล่องควบคุม',
                'Connect your phone to the control box Wi-Fi first, then connect the controller.',
              ),
            ),
            const SizedBox(height: 14),
            if (onConfigure != null)
              FilledButton.icon(
                onPressed: busy ? null : onConfigure,
                icon: const Icon(Icons.format_list_numbered_rounded),
                label: Text(
                  context.l10n.text(
                    'เริ่มตั้งค่ากล่องควบคุม และ Wi-Fi',
                    'Start control box and Wi-Fi setup',
                  ),
                ),
              ),
            const SizedBox(height: 12),
            Text(
              context.l10n.text(
                'กล่องควบคุมเคยตั้งค่า Wi-Fi แล้ว',
                'Control box was already configured',
              ),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 6),
            OutlinedButton.icon(
              onPressed: busy ? null : onConnect,
              icon: const Icon(AppIcons.link),
              label: Text(
                context.l10n.text(
                  'เชื่อมต่อกล่องควบคุม ที่บันทึกไว้',
                  'Connect saved control box',
                ),
              ),
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: autoConnect,
              onChanged: busy ? null : onAutoConnectChanged,
              title: Text(
                context.l10n.text(
                  'เชื่อมต่ออัตโนมัติเมื่อเปิดหน้านี้',
                  'Connect automatically when this page opens',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DeviceInfoCard extends StatelessWidget {
  const _DeviceInfoCard({required this.controller});
  final SmartFarmController controller;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              context.l10n.text('ข้อมูลกล่องควบคุม', 'Control box information'),
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 12),
            _InfoRow(label: 'Device ID', value: controller.deviceId ?? '—'),
            _InfoRow(
              label: 'Firmware',
              value: controller.firmwareVersion ?? '—',
            ),
            _InfoRow(
              label: controller.managedLink
                  ? context.l10n.text('Wi-Fi ของกล่อง', 'Box Wi-Fi')
                  : context.l10n.text('เครือข่าย', 'Network'),
              value:
                  controller.accessPointSsid ??
                  controller.connectionMode ??
                  '—',
            ),
            if (!controller.managedLink)
              _InfoRow(label: 'IP', value: controller.accessPointIp ?? '—'),
            _InfoRow(
              label: context.l10n.text('รีเลย์', 'Relays'),
              value: (controller.relayCount ?? controller.relays.length)
                  .toString(),
            ),
            _InfoRow(
              label: context.l10n.text('เวลาตอบสนอง', 'Response'),
              value: controller.lastResponseMs == null
                  ? '—'
                  : '${controller.lastResponseMs} ms',
            ),
          ],
        ),
      ),
    );
  }
}

class _NetworkSetupEntry extends StatelessWidget {
  const _NetworkSetupEntry({required this.managed, required this.onTap});
  final bool managed;
  final Future<void> Function()? onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        leading: const Icon(Icons.router_rounded),
        title: Text(
          managed
              ? context.l10n.text('เปลี่ยน Wi-Fi ของกล่อง', 'Change box Wi-Fi')
              : context.l10n.text(
                  'ตั้งค่ากล่องควบคุม และ Wi-Fi',
                  'Control box and Wi-Fi setup',
                ),
        ),
        subtitle: Text(
          managed
              ? context.l10n.text(
                  'ใช้เมื่อย้ายกล่องหรือเปลี่ยนเราเตอร์ ต้องอยู่ใกล้กล่อง',
                  'When moving the box or changing router. Stay near the box.',
                )
              : context.l10n.text(
                  'เปลี่ยน Wi-Fi บ้านหรือฟาร์มได้ตลอด แม้กล่องควบคุมเชื่อมต่ออยู่',
                  'Change the home or farm Wi-Fi at any time, even while connected.',
                ),
        ),
        trailing: const Icon(AppIcons.chevronRight),
        onTap: onTap == null ? null : () => onTap!(),
      ),
    );
  }
}

class _AdvancedEntry extends StatelessWidget {
  const _AdvancedEntry({required this.managed, required this.onTap});
  final bool managed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        onTap: onTap,
        leading: const Icon(AppIcons.slidersHorizontal),
        title: Text(
          context.l10n.text('ขั้นสูง', 'Advanced'),
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        subtitle: Text(
          managed
              ? context.l10n.text(
                  'Diagnostics และ Event Log',
                  'Diagnostics and event log',
                )
              : context.l10n.text(
                  'URL, API, เครือข่าย, Diagnostics และ Event Log',
                  'URL, API, network, diagnostics and event log',
                ),
        ),
        trailing: const Icon(AppIcons.chevronRight),
      ),
    );
  }
}

class _ControllerAdvancedPage extends StatefulWidget {
  const _ControllerAdvancedPage({
    required this.controller,
    required this.initialAutoReconnect,
    required this.onBaseUrlChanged,
    required this.onAutoReconnectChanged,
  });

  final SmartFarmController controller;
  final bool initialAutoReconnect;
  final ValueChanged<String> onBaseUrlChanged;
  final ValueChanged<bool> onAutoReconnectChanged;

  @override
  State<_ControllerAdvancedPage> createState() =>
      _ControllerAdvancedPageState();
}

class _ControllerAdvancedPageState extends State<_ControllerAdvancedPage> {
  late final TextEditingController _urlController;
  late bool _autoReconnect;

  @override
  void initState() {
    super.initState();
    _urlController = TextEditingController(text: widget.controller.baseUrl);
    _autoReconnect = widget.initialAutoReconnect;
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        return Scaffold(
          appBar: AppBar(title: Text(context.l10n.text('ขั้นสูง', 'Advanced'))),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            children: <Widget>[
              if (!widget.controller.managedLink) Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Text(
                        context.l10n.text('การเชื่อมต่อ', 'Connection'),
                        style: const TextStyle(fontWeight: FontWeight.w900),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _urlController,
                        enabled:
                            !widget.controller.connected &&
                            !widget.controller.requestInProgress,
                        keyboardType: TextInputType.url,
                        decoration: const InputDecoration(
                          labelText: 'ที่อยู่กล่องควบคุม (URL)',
                          hintText: 'http://192.168.4.1',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: OutlinedButton(
                              onPressed: widget.controller.connected
                                  ? null
                                  : () {
                                      widget.controller.resetBaseUrl();
                                      _urlController.text =
                                          widget.controller.baseUrl;
                                      widget.onBaseUrlChanged(
                                        widget.controller.baseUrl,
                                      );
                                    },
                              child: Text(
                                context.l10n.text('ค่าเริ่มต้น', 'Default'),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: FilledButton(
                              onPressed: widget.controller.connected
                                  ? null
                                  : () {
                                      widget.controller.setBaseUrl(
                                        _urlController.text,
                                      );
                                      _urlController.text =
                                          widget.controller.baseUrl;
                                      widget.onBaseUrlChanged(
                                        widget.controller.baseUrl,
                                      );
                                      FocusScope.of(context).unfocus();
                                    },
                              child: Text(
                                context.l10n.text('บันทึก URL', 'Save URL'),
                              ),
                            ),
                          ),
                        ],
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: _autoReconnect,
                        onChanged: (bool value) {
                          setState(() => _autoReconnect = value);
                          widget.onAutoReconnectChanged(value);
                        },
                        title: Text(
                          context.l10n.text(
                            'เชื่อมต่อใหม่อัตโนมัติ',
                            'Automatic reconnect',
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        context.l10n.text(
                          'API และการวินิจฉัยระบบ',
                          'API and diagnostics',
                        ),
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w900),
                      ),
                      const SizedBox(height: 10),
                      _InfoRow(
                        label: context.l10n.text('โปรโตคอล', 'Protocol'),
                        value:
                            widget.controller.protocolVersion?.toString() ??
                            '—',
                      ),
                      _InfoRow(
                        label: 'API',
                        value: widget.controller.apiVersion?.toString() ?? '—',
                      ),
                      _InfoRow(
                        label: context.l10n.text(
                          'ล้มเหลวต่อเนื่อง',
                          'Failures',
                        ),
                        value: widget.controller.consecutiveFailures.toString(),
                      ),
                      _InfoRow(
                        label: context.l10n.text('ไคลเอนต์', 'Clients'),
                        value:
                            widget.controller.wifiClientCount?.toString() ??
                            '—',
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              _LogCard(controller: widget.controller),
              const SizedBox(height: 12),
              Card(
                child: ListTile(
                  leading: const Icon(Icons.router_outlined),
                  title: Text(
                    context.l10n.text(
                      'การเชื่อมต่อของกล่องควบคุม',
                      'Control box connectivity',
                    ),
                  ),
                  subtitle: Text(
                    widget.controller.managedLink
                        ? context.l10n.text(
                            'แอปเลือกเส้นทางเอง: อยู่ใน Wi-Fi เดียวกับกล่องจะคุยตรง (เร็ว) ไม่อย่างนั้นจะผ่านอินเทอร์เน็ต และสลับให้เองระหว่างใช้งาน กล่องยังทำงานอัตโนมัติตามตารางแม้ปิดแอป',
                            'The app picks the route itself: direct on the same Wi-Fi (fast), otherwise via the internet, switching automatically. The box keeps running its schedule even when the app is closed.',
                          )
                        : context.l10n.text(
                            'โหมดในบ้านเท่านั้น ถ้าต้องการใช้งานนอกบ้าน ให้เข้าสู่ระบบแล้วเพิ่มกล่องใน "ฟาร์มของฉัน" กล่องยังทำงานอัตโนมัติตามตารางแม้ปิดแอป',
                            'Local-only mode. To use it away from home, sign in and add the box in "My farms". The box keeps running its schedule even when the app is closed.',
                          ),
                  ),
                  isThreeLine: true,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: <Widget>[
          SizedBox(width: 110, child: Text(label)),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

class _LogCard extends StatelessWidget {
  const _LogCard({required this.controller});
  final SmartFarmController controller;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    context.l10n.text(
                      'บันทึกเหตุการณ์และ HTTP',
                      'Event and HTTP log',
                    ),
                    style: const TextStyle(fontWeight: FontWeight.w900),
                  ),
                ),
                TextButton(
                  onPressed: controller.logs.isEmpty
                      ? null
                      : controller.clearLogs,
                  child: Text(context.l10n.text('ล้าง', 'Clear')),
                ),
              ],
            ),
            const Divider(),
            if (controller.logs.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Center(
                  child: Text(
                    context.l10n.text('ยังไม่มีเหตุการณ์', 'No events yet'),
                  ),
                ),
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 280),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: controller.logs.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 5),
                  itemBuilder: (_, int index) => SelectableText(
                    controller.logs[index],
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
