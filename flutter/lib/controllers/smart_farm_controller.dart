import 'dart:async';

import 'package:flutter/foundation.dart';

import '../services/esp32_http_service.dart';
import '../services/hybrid_box_client.dart';
import '../models/accessory_manifest.dart';
import '../models/controller_identity.dart';
import '../models/automation_rule.dart';
import '../models/system_clock_state.dart';
import '../models/device_runtime_state.dart';
import '../models/controller_snapshot.dart';
import '../services/snapshot_cache_service.dart';

class RelayViewState {
  const RelayViewState({
    required this.channel,
    required this.name,
    required this.on,
    this.overrideActive = false,
    this.autoOffAt,
  });

  final int channel;
  final String name;
  final bool on;
  final bool overrideActive;

  /// เวลาที่กล่องจะปิดช่องนี้เอง (สั่งเปิดเองมีเวลาเสมอ) null = ไม่ได้เปิดด้วยคำสั่งมือ
  final DateTime? autoOffAt;

  RelayViewState copyWith({
    String? name,
    bool? on,
    bool? overrideActive,
    DateTime? autoOffAt,
    bool clearAutoOff = false,
  }) {
    return RelayViewState(
      channel: channel,
      name: name ?? this.name,
      on: on ?? this.on,
      overrideActive: overrideActive ?? this.overrideActive,
      autoOffAt: clearAutoOff ? null : autoOffAt ?? this.autoOffAt,
    );
  }
}

class ControllerLogEntry {
  const ControllerLogEntry({
    required this.id,
    required this.message,
    required this.timestamp,
  });

  final String id;
  final String message;
  final DateTime timestamp;
}

class SmartFarmController extends ChangeNotifier {
  static const int hardwareRelayCount = 8;
  SmartFarmController({
    Esp32HttpService? httpService,
    this.pollInterval = const Duration(seconds: 2),
    this.languageCode = 'th',
    String initialBaseUrl = 'http://192.168.4.1',
    this.boxRoute,
    this.cloudPollInterval = const Duration(seconds: 10),
  }) : _http = httpService ?? Esp32HttpService() {
    _http.baseUrl = initialBaseUrl;
    boxRoute?.addListener(_onRouteChanged);
    status = _text(
      'ยังไม่ได้เชื่อมต่อกล่องควบคุม',
      'Control box is not connected',
    );
    _resizeRelays(hardwareRelayCount);
    relayCount = hardwareRelayCount;
  }

  final Esp32HttpService _http;
  final SnapshotCacheService _snapshotCache = SnapshotCacheService();
  final Duration pollInterval;
  final String languageCode;

  /// มีค่า = เปิดจากบัญชี (ฟาร์มของฉัน) แอปเลือกเส้นทางในบ้าน/ผ่านอินเทอร์เน็ตเอง
  /// ไม่ต้องตั้ง URL หรือกดเชื่อมต่อ/ตัดการเชื่อมต่อเอง
  final ValueListenable<BoxRoute>? boxRoute;

  /// ผ่านอินเทอร์เน็ตถามห่างกว่าในบ้าน เพื่อประหยัดโควตาคลาวด์
  final Duration cloudPollInterval;

  /// ใช้ช่องทางเดียวกับหน้าอื่น (ในบ้าน/ผ่านอินเทอร์เน็ต) สำหรับงานเสริม เช่น ดาวน์โหลดข้อมูลฟาร์ม
  Esp32HttpService get http => _http;

  bool get managedLink => boxRoute != null;
  bool get viaCloud => boxRoute?.value == BoxRoute.cloud;

  Duration get _currentPollInterval => viaCloud ? cloudPollInterval : pollInterval;

  void _onRouteChanged() {
    final r = boxRoute?.value;
    if (r == BoxRoute.local || r == BoxRoute.cloud) {
      _addLog(r == BoxRoute.local ? 'ROUTE LOCAL (Wi-Fi)' : 'ROUTE CLOUD (internet)');
    }
    if (_pollingEnabled) _startPolling();
    _notify();
  }

  Timer? _pollTimer;
  bool _requestInProgress = false;

  /// การอ่านค่าตามรอบ แยกจากคำสั่ง: ผู้ใช้กดปุ่มได้เสมอแม้กำลังอ่านค่าอยู่
  bool _pollInProgress = false;

  /// เพิ่มทุกครั้งที่ส่งคำสั่ง ใช้ทิ้งสถานะรีเลย์ที่อ่านไว้ก่อนคำสั่ง (ข้อมูลเก่ากว่าคำสั่ง)
  int _commandEpoch = 0;
  Future<void> _commandTail = Future<void>.value();
  bool _disposed = false;
  bool _pollingEnabled = false;
  int _connectionGeneration = 0;

  bool connected = false;
  String status = '';
  String? deviceId;
  String? firmwareVersion;
  int? protocolVersion;
  int? apiVersion;
  String? connectionMode;
  String? accessPointSsid;
  String? accessPointIp;
  int? relayCount;
  int? uptimeMs;
  int? wifiClientCount;
  int? wifiRssi;
  int? freeHeap;
  int? lastResponseMs;
  int consecutiveFailures = 0;
  int stateFailures = 0;
  int clockFailures = 0;
  int snapshotFailures = 0;
  bool emergencyLatched = false;
  DateTime? lastUpdated;

  double? soilMoisture;

  /// โมดูลดินต่ออยู่แต่โพรบหลุด/อยู่ในอากาศ (กล่อง cloud-18 ขึ้นไป)
  bool soilProbeOpen = false;
  double? waterLevel;
  double? lux;
  double? busVolts;
  double? temperature;
  double? humidity;

  List<AccessoryManifest> accessories = const <AccessoryManifest>[];
  ControllerIdentity identity = ControllerIdentity.empty;
  String hardwareProfile = 'plug_and_play_v1';
  int accessorySchemaVersion = 1;
  SystemClockState clock = const SystemClockState(
    available: false,
    valid: false,
    source: 'none',
  );
  DateTime? _controllerClockBaseline;
  DateTime? _controllerClockReceivedAt;
  List<AutomationRule> automationRules = const <AutomationRule>[];
  List<DeviceRuntimeState> deviceRuntime = const <DeviceRuntimeState>[];
  int snapshotRevision = 0;

  final List<RelayViewState> relays = <RelayViewState>[];
  final List<String> logs = <String>[];
  final List<ControllerLogEntry> _logEntries = <ControllerLogEntry>[];
  int _nextLogSequence = 0;

  List<ControllerLogEntry> get logEntries =>
      List<ControllerLogEntry>.unmodifiable(_logEntries);

  String get baseUrl => _http.baseUrl;
  bool get requestInProgress => _requestInProgress || _pollInProgress;

  /// ส่งคำสั่งทีละรายการตามลำดับที่กด ไม่ทิ้งคำสั่งใด
  Future<T> _command<T>(Future<T> Function() job) {
    final done = Completer<T>();
    _commandTail = _commandTail.whenComplete(() async {
      try {
        done.complete(await job());
      } catch (error, stack) {
        done.completeError(error, stack);
      }
    });
    return done.future;
  }
  bool get autoReconnectEnabled => _pollingEnabled;
  bool get hasDeviceData => deviceId != null || firmwareVersion != null;

  /// Global controller time shared by every screen.
  ///
  /// The date/time may still be displayed when DS3231 reports lostPower, but
  /// [clock.valid] remains false so schedule automation stays safely blocked.
  DateTime? get estimatedControllerDateTime {
    final baseline = _controllerClockBaseline;
    final receivedAt = _controllerClockReceivedAt;
    if (baseline == null || receivedAt == null) return null;
    return baseline.add(DateTime.now().difference(receivedAt));
  }

  void _applyClockPayload(Map<String, dynamic> data) {
    final payload = Map<String, dynamic>.from(data['clock'] as Map? ?? data);
    final nextClock = SystemClockState.fromJson(payload);
    final previousClock = clock;
    clock = nextClock;
    final receivedDateTime = nextClock.dateTimeLocal;
    if (receivedDateTime != null) {
      final now = DateTime.now();
      final currentEstimate = estimatedControllerDateTime;
      final driftSeconds = currentEstimate == null
          ? null
          : receivedDateTime.difference(currentEstimate).inMilliseconds.abs() /
                1000.0;
      final clockStateChanged =
          previousClock.valid != nextClock.valid ||
          previousClock.available != nextClock.available ||
          previousClock.source != nextClock.source;
      if (currentEstimate == null ||
          clockStateChanged ||
          driftSeconds == null ||
          driftSeconds >= 2.0) {
        _controllerClockBaseline = receivedDateTime;
        _controllerClockReceivedAt = now;
      }
    } else if (!nextClock.available) {
      _controllerClockBaseline = null;
      _controllerClockReceivedAt = null;
    }
  }

  void setBaseUrl(String value) {
    if (connected || _requestInProgress) {
      return;
    }

    _connectionGeneration++;
    _http.baseUrl = value;
    status = _text(
      'พร้อมเชื่อมต่อ ${_http.baseUrl}',
      'Ready to connect to ${_http.baseUrl}',
    );
    _notify();
  }

  void resetBaseUrl() {
    setBaseUrl('http://192.168.4.1');
  }

  Future<void> connect() async {
    final cached = await _snapshotCache.load();
    if (cached != null && automationRules.isEmpty) {
      automationRules = cached.rules;
      deviceRuntime = cached.runtime;
      snapshotRevision = cached.revision;
      _notify();
    }
    if (_requestInProgress) {
      return;
    }

    final int generation = ++_connectionGeneration;
    _pollTimer?.cancel();
    _pollingEnabled = true;
    _requestInProgress = true;
    stateFailures = 0;
    clockFailures = 0;
    snapshotFailures = 0;
    status = _text(
      'กำลังตรวจสอบกล่องควบคุมที่ ${_http.baseUrl}...',
      'Checking control box at ${_http.baseUrl}...',
    );
    _addLog('CONNECT ${_http.baseUrl}');
    _notify();

    final stopwatch = Stopwatch()..start();
    try {
      final device = await _http.getDevice();
      if (!_isCurrent(generation)) return;
      _applyDevice(device);

      // /api/device is the reachability contract. State, clock and snapshot
      // are independent health domains and may recover without disconnecting.
      connected = true;
      consecutiveFailures = 0;

      try {
        final state = await _http.getState();
        if (!_isCurrent(generation)) return;
        _applyState(state);
        stateFailures = 0;
      } catch (error) {
        stateFailures++;
        _addLog('CONNECT STATE DEGRADED $error');
      }

      try {
        final clockData = await _http.getClock();
        if (!_isCurrent(generation)) return;
        _applyClockPayload(clockData);
        clockFailures = 0;
        if (!clock.valid) {
          _addLog('RTC NOT READY quality=${clock.quality}; manual sync required');
        }
      } catch (error) {
        clockFailures++;
        _addLog('CONNECT CLOCK DEGRADED $error');
      }

      try {
        final snapshotData = await _http.getSnapshot();
        if (!_isCurrent(generation)) return;
        final snapshot = ControllerSnapshot.fromJson(snapshotData);
        automationRules = snapshot.rules;
        deviceRuntime = snapshot.runtime;
        snapshotRevision = snapshot.revision;
        snapshotFailures = 0;
        await _snapshotCache.save(snapshotData);
      } catch (error) {
        snapshotFailures++;
        _addLog('CONNECT SNAPSHOT DEGRADED $error');
      }

      stopwatch.stop();
      lastResponseMs = stopwatch.elapsedMilliseconds;
      lastUpdated = DateTime.now();
      final degraded =
          stateFailures > 0 || clockFailures > 0 || snapshotFailures > 0;
      status = degraded
          ? _text(
              'เชื่อมต่อแล้ว แต่ข้อมูลบางส่วนกำลังฟื้นตัว',
              'Connected; some data is recovering',
            )
          : _text(
              'เชื่อมต่อกล่องควบคุมสำเร็จ',
              'Control box connected successfully',
            );
      _addLog(
        'CONNECTED deviceId=${deviceId ?? "-"} '
        'ssid=${accessPointSsid ?? "-"} ${lastResponseMs}ms',
      );
      _startPolling();
    } catch (error) {
      if (!_isCurrent(generation)) return;
      connected = false;
      consecutiveFailures++;
      status = _text('เชื่อมต่อไม่สำเร็จ: $error', 'Connection failed: $error');
      _addLog('CONNECT ERROR $error');
      _startPolling();
    } finally {
      if (_isCurrent(generation)) {
        _requestInProgress = false;
        _notify();
      }
    }
  }

  void disconnect() {
    _connectionGeneration++;
    _pollingEnabled = false;
    _pollTimer?.cancel();
    _pollTimer = null;
    _requestInProgress = false;
    connected = false;
    consecutiveFailures = 0;
    stateFailures = 0;
    clockFailures = 0;
    snapshotFailures = 0;
    lastResponseMs = null;
    status = _text('ตัดการเชื่อมต่อแล้ว', 'Disconnected');
    _addLog('DISCONNECTED');
    _notify();
  }

  Future<void> refreshState() async {
    if (_requestInProgress || _pollInProgress || !_pollingEnabled) {
      return;
    }

    final int generation = _connectionGeneration;
    _pollInProgress = true;
    final int epoch = _commandEpoch;
    final stopwatch = Stopwatch()..start();

    try {
      var reachable = false;
      Object? reachabilityError;

      try {
        final state = await _http.getState();
        if (!_isCurrent(generation)) return;
        _applyState(state, includeOutputs: epoch == _commandEpoch);
        stateFailures = 0;
        reachable = true;
      } catch (error) {
        stateFailures++;
        _addLog('STATE DEGRADED $error');

        // State can be temporarily busy while the lightweight identity route
        // is still reachable. Probe /api/device before counting link loss.
        try {
          final device = await _http.getDevice();
          if (!_isCurrent(generation)) return;
          _applyDevice(device);
          reachable = true;
        } catch (probeError) {
          reachabilityError = probeError;
        }
      }

      if (!reachable) {
        lastResponseMs = null;
        consecutiveFailures++;
        if (consecutiveFailures >= 3) {
          connected = false;
          status = _text(
            'ขาดการเชื่อมต่อ กำลังลองใหม่ ($consecutiveFailures)',
            'Connection lost. Retrying ($consecutiveFailures)',
          );
        } else {
          status = _text(
            'สัญญาณไม่เสถียร กำลังตรวจสอบ ($consecutiveFailures/3)',
            'Connection degraded; checking ($consecutiveFailures/3)',
          );
        }
        _addLog('POLL REACHABILITY ERROR $reachabilityError');
        return;
      }

      connected = true;
      consecutiveFailures = 0;
      lastUpdated = DateTime.now();

      try {
        final clockData = await _http.getClock();
        if (!_isCurrent(generation)) return;
        _applyClockPayload(clockData);
        clockFailures = 0;
        if (!clock.valid) {
          _addLog('RTC DEGRADED quality=${clock.quality}; no automatic write');
        }
      } catch (error) {
        clockFailures++;
        _addLog('CLOCK DEGRADED $error');
      }

      try {
        final snapshotData = await _http.getSnapshot();
        if (!_isCurrent(generation)) return;
        final snapshot = ControllerSnapshot.fromJson(snapshotData);
        automationRules = snapshot.rules;
        deviceRuntime = snapshot.runtime;
        snapshotRevision = snapshot.revision;
        snapshotFailures = 0;
        await _snapshotCache.save(snapshotData);
      } catch (error) {
        snapshotFailures++;
        _addLog('SNAPSHOT DEGRADED $error');
      }

      stopwatch.stop();
      lastResponseMs = stopwatch.elapsedMilliseconds;
      final degraded =
          stateFailures > 0 || clockFailures > 0 || snapshotFailures > 0;
      status = degraded
          ? _text(
              'ออนไลน์ • ข้อมูลบางส่วนกำลังฟื้นตัว',
              'Online • some data is recovering',
            )
          : _text(
              'ข้อมูลจริงล่าสุด ${_formatTime(lastUpdated!)}',
              'Live data updated ${_formatTime(lastUpdated!)}',
            );
    } finally {
      _pollInProgress = false;
      if (_isCurrent(generation)) _notify();
    }
  }

  Future<void> refreshNow() async {
    if (!_pollingEnabled) {
      _pollingEnabled = true;
      _startPolling();
    }
    await refreshState();
  }

  Future<void> refreshClock() async {
    if (!connected) return;
    try {
      final data = await _http.getClock();
      _applyClockPayload(data);
      clockFailures = 0;
      _notify();
    } catch (error) {
      clockFailures++;
      _addLog('CLOCK ERROR $error');
    }
  }

  Future<bool> syncClock() async {
    if (!connected) return false;
    try {
      final data = await _http.syncClock();
      _applyClockPayload(data);
      clockFailures = 0;
      status = clock.valid
          ? _text('ตั้งเวลาของกล่องสำเร็จ', 'Box time synchronized')
          : _text('นาฬิกาของกล่องยังไม่พร้อม', 'Box clock is not ready yet');
      _addLog('CLOCK SYNC valid=${clock.valid} quality=${clock.quality}');
      _notify();
      return clock.valid;
    } catch (error) {
      status = _text('ตั้งเวลาของกล่องไม่สำเร็จ: $error', 'Time sync failed: $error');
      _addLog('CLOCK SYNC ERROR $error');
      _notify();
      return false;
    }
  }

  Future<void> refreshSnapshot() async {
    if (!connected) return;
    try {
      final data = await _http.getSnapshot();
      final snapshot = ControllerSnapshot.fromJson(data);
      automationRules = snapshot.rules;
      deviceRuntime = snapshot.runtime;
      snapshotRevision = snapshot.revision;
      snapshotFailures = 0;
      await _snapshotCache.save(data);
      _notify();
    } catch (error) {
      snapshotFailures++;
      _addLog('SNAPSHOT ERROR $error');
    }
  }

  Future<Map<String, dynamic>?> requestDevice(
    String deviceId,
    bool on, {
    bool force = false,
    int overrideSeconds = 300,
  }) async {
    if (!connected) return null;
    try {
      final result = await _http.requestDevice(
        deviceId: deviceId,
        on: on,
        force: force,
        overrideSeconds: overrideSeconds,
      );
      await refreshSnapshot();
      return result;
    } catch (error) {
      status = 'ส่งคำขออุปกรณ์ไม่สำเร็จ: $error';
      _notify();
      return null;
    }
  }

  Future<bool> saveDeviceProfile(Map<String, dynamic> profile) async {
    if (!connected) return false;
    try {
      await _http.saveDeviceProfile(profile);
      await refreshSnapshot();
      return true;
    } catch (error) {
      status = 'บันทึกแผนอุปกรณ์ไม่สำเร็จ: $error';
      _notify();
      return false;
    }
  }

  Future<bool> deleteDeviceProfile(String deviceId) async {
    if (!connected) return false;
    try {
      await _http.deleteDeviceProfile(deviceId);
      await refreshSnapshot();
      return true;
    } catch (error) {
      status = 'ลบอุปกรณ์ไม่สำเร็จ: $error';
      _notify();
      return false;
    }
  }

  Future<void> refreshAutomationRules() async {
    if (!connected) return;
    try {
      final data = await _http.getAutomations();
      final raw = data['rules'] as List? ?? const [];
      automationRules = raw
          .whereType<Map>()
          .map((e) => AutomationRule.fromJson(Map<String, dynamic>.from(e)))
          .toList();
      _notify();
    } catch (error) {
      _addLog('AUTOMATION LOAD ERROR $error');
    }
  }

  Future<bool> saveAutomationRule(AutomationRule rule) async {
    if (!connected) {
      status = _text(
        'ต้องเชื่อมต่อกล่องควบคุมก่อนบันทึก',
        'Connect the control box before saving',
      );
      _notify();
      return false;
    }
    try {
      await _http.saveAutomation(rule.toJson());
      await refreshAutomationRules();
      return true;
    } catch (error) {
      status = 'บันทึกเงื่อนไขไม่สำเร็จ: $error';
      _notify();
      return false;
    }
  }

  Future<bool> deleteAutomationRule(String id) async {
    if (!connected) return false;
    try {
      await _http.deleteAutomation(id);
      await refreshAutomationRules();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> testAutomationRule(String id) async {
    if (!connected || emergencyLatched) return false;
    try {
      await _http.testAutomation(id);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// หยุดฉุกเฉิน: ส่งทันทีเสมอ ไม่รอคิว ไม่สนว่ากำลังอ่านค่าหรือส่งคำสั่งอื่นอยู่
  Future<bool> emergencyStop() async {
    final int generation = _connectionGeneration;
    _commandEpoch++;
    status = _text(
      'กำลังปิดอุปกรณ์ทุกช่อง...',
      'Turning off every output channel...',
    );
    _notify();

    try {
      final response = await _http.emergencyStop();
      if (_disposed) return false;
      _commandEpoch++;
      emergencyLatched = response['emergencyLatched'] == true;
      for (var i = 0; i < relays.length; i++) {
        relays[i] = relays[i].copyWith(on: false, overrideActive: true, clearAutoOff: true);
      }
      status = _text(
        'ปิดฉุกเฉินแล้ว ระบบอัตโนมัติถูกล็อกไม่ให้เปิดรีเลย์',
        'Emergency stop is active. Automation cannot turn relays back on.',
      );
      _addLog('POST /api/emergency-stop');
      return true;
    } catch (error) {
      if (!_isCurrent(generation)) return false;
      status = _text(
        'ปิดฉุกเฉินไม่สำเร็จ: $error',
        'Emergency stop failed: $error',
      );
      _addLog('POST /api/emergency-stop ERROR $error');
      return false;
    } finally {
      _notify();
    }
  }

  Future<bool> releaseEmergencyStop() async {
    if (!connected) return false;
    return _command(() async {
      final int generation = _connectionGeneration;
      _commandEpoch++;
      try {
        final response = await _http.releaseEmergencyStop();
        if (!_isCurrent(generation)) return false;
        _commandEpoch++;
        emergencyLatched = response['emergencyLatched'] == true;
        status = _text('ยกเลิกล็อกฉุกเฉินแล้ว', 'Emergency lock released');
        return true;
      } catch (error) {
        if (!_isCurrent(generation)) return false;
        status = _text(
          'ยกเลิกล็อกฉุกเฉินไม่สำเร็จ: $error',
          'Unable to release emergency lock: $error',
        );
        return false;
      } finally {
        _notify();
      }
    });
  }

  /// เปิด/ปิดช่องแบบมีเวลา (เช่น "รดเลย 5 นาที") กล่องปิดเองเมื่อครบเวลา
  Future<bool> setRelayTimed(int channel, bool on, int seconds) =>
      _sendRelay(channel, on, seconds);

  Future<bool> setRelay(int channel, bool on) => _sendRelay(channel, on, 300);

  Future<bool> _sendRelay(int channel, bool on, int seconds) async {
    if (channel < 0 || channel >= relays.length) {
      status = _text(
        'ช่องรีเลย์ไม่ถูกต้อง: $channel',
        'Invalid relay channel: $channel',
      );
      _notify();
      return false;
    }
    if (!connected) {
      status = _text(
        'ยังไม่ได้เชื่อมต่อกล่องควบคุม',
        'Control box is not connected',
      );
      _notify();
      return false;
    }

    final succeeded = await _command(() async {
      final int generation = _connectionGeneration;
      final previous = relays[channel];
      _commandEpoch++;
      relays[channel] = previous.copyWith(on: on, clearAutoOff: true);
      status = _text(
        'กำลังสั่ง CH ${channel + 1}...',
        'Sending command to CH ${channel + 1}...',
      );
      _notify();
      try {
        final response = await _http.setRelay(
          channel: channel,
          on: on,
          overrideSeconds: seconds,
        );
        if (!_isCurrent(generation)) return false;
        _commandEpoch++;
        final nowOn = response['on'] == true;
        relays[channel] = relays[channel].copyWith(
          on: nowOn,
          overrideActive: response['overrideActive'] != false,
          autoOffAt: nowOn ? DateTime.now().add(Duration(seconds: seconds)) : null,
          clearAutoOff: !nowOn,
        );
        connected = true;
        consecutiveFailures = 0;
        status = _text(
          'สั่ง ${relays[channel].name} สำเร็จ',
          '${relays[channel].name} updated successfully',
        );
        _addLog('POST /api/relay CH=$channel ON=${response['on']}');
        return true;
      } catch (error) {
        if (!_isCurrent(generation)) return false;
        relays[channel] = previous;
        status = _text(
          'สั่งรีเลย์ไม่สำเร็จ: $error',
          'Relay command failed: $error',
        );
        _addLog('POST /api/relay ERROR $error');
        return false;
      } finally {
        _notify();
      }
    });

    if (_pollingEnabled && !_disposed) unawaited(refreshState());
    return succeeded;
  }

  String _text(String thai, String english) {
    return languageCode == 'th' ? thai : english;
  }

  bool _isCurrent(int generation) {
    return !_disposed && generation == _connectionGeneration;
  }

  void _startPolling() {
    _pollTimer?.cancel();
    if (!_pollingEnabled) {
      return;
    }

    // ตั้งรอบถัดไปทีละครั้ง ให้ระยะห่างเปลี่ยนตามเส้นทางที่ใช้อยู่
    _pollTimer = Timer(_currentPollInterval, () async {
      await refreshState();
      if (_pollingEnabled && !_disposed) _startPolling();
    });
  }

  void _applyDevice(Map<String, dynamic> data) {
    identity = ControllerIdentity.fromJson(data);
    accessorySchemaVersion = identity.accessorySchemaVersion;
    deviceId = _textOrNull(data['deviceId']);
    firmwareVersion = _textOrNull(data['firmwareVersion']);
    protocolVersion = _toInt(data['protocolVersion']);
    apiVersion = _toInt(data['apiVersion']);
    connectionMode = _textOrNull(data['mode']);
    accessPointSsid = _textOrNull(data['ssid']);
    accessPointIp = _textOrNull(data['ip']);
    final reportedRelayCount = _toInt(data['relayCount']);
    relayCount = hardwareRelayCount;
    if (reportedRelayCount != null &&
        reportedRelayCount != hardwareRelayCount) {
      _addLog(
        'RELAY PROFILE MISMATCH reported=$reportedRelayCount expected=$hardwareRelayCount',
      );
    }
    wifiClientCount = _toInt(data['wifiClientCount']) ?? wifiClientCount;
    wifiRssi = _toInt(data['rssi']) ?? wifiRssi;
    freeHeap = _toInt(data['freeHeap']) ?? freeHeap;
    hardwareProfile = _textOrNull(data['hardwareProfile']) ?? hardwareProfile;
    accessorySchemaVersion =
        _toInt(data['accessorySchemaVersion']) ?? accessorySchemaVersion;
    identity = ControllerIdentity(
      controllerId: deviceId ?? identity.controllerId,
      displayName: identity.displayName,
      hardwareProfile: hardwareProfile,
      relayCount: relayCount ?? hardwareRelayCount,
      firmwareVersion: firmwareVersion ?? identity.firmwareVersion,
      accessorySchemaVersion: accessorySchemaVersion,
    );
    _applyAccessories(data['accessories']);

    final count = relayCount;
    if (count != null && count >= 0) {
      _resizeRelays(count);
    }
  }

  void _applyState(Map<String, dynamic> data, {bool includeOutputs = true}) {
    deviceId = _textOrNull(data['deviceId']) ?? deviceId;
    firmwareVersion = _textOrNull(data['firmwareVersion']) ?? firmwareVersion;
    protocolVersion = _toInt(data['protocolVersion']) ?? protocolVersion;
    apiVersion = _toInt(data['apiVersion']) ?? apiVersion;
    uptimeMs = _toInt(data['uptimeMs']);
    if (includeOutputs) emergencyLatched = data['emergencyLatched'] == true;
    wifiClientCount = _toInt(data['wifiClientCount']);
    wifiRssi = _toInt(data['rssi']) ?? wifiRssi;
    freeHeap = _toInt(data['freeHeap']) ?? freeHeap;
    hardwareProfile = _textOrNull(data['hardwareProfile']) ?? hardwareProfile;
    accessorySchemaVersion =
        _toInt(data['accessorySchemaVersion']) ?? accessorySchemaVersion;
    identity = ControllerIdentity(
      controllerId: deviceId ?? identity.controllerId,
      displayName: identity.displayName,
      hardwareProfile: hardwareProfile,
      relayCount: relayCount ?? hardwareRelayCount,
      firmwareVersion: firmwareVersion ?? identity.firmwareVersion,
      accessorySchemaVersion: accessorySchemaVersion,
    );
    _applyAccessories(data['accessories']);

    final metrics = data['metrics'];
    if (metrics is Map) {
      soilMoisture = _toDouble(metrics['soilMoisture']);
      soilProbeOpen = metrics['soilProbe'] == 'open';
      waterLevel = _toDouble(metrics['waterLevel']);
      lux = _toDouble(metrics['lux']);
      busVolts = _toDouble(metrics['busVolts']);
      temperature = _toDouble(metrics['temperature']);
      humidity = _toDouble(metrics['humidity']);
    }

    if (includeOutputs) {
      _applyRelayList(data['relays']);
      _applyAutoOff(data['manualOverrides']);
    }
  }

  void _applyAutoOff(dynamic raw) {
    if (raw is! List) return;
    final now = DateTime.now();
    for (final item in raw) {
      if (item is! Map) continue;
      final channel = _toInt(item['channel']);
      if (channel == null || channel < 0 || channel >= relays.length) continue;
      final left = _toInt(item['remainingSeconds']) ?? 0;
      final timed = item['active'] == true && item['forcedOn'] == true && relays[channel].on;
      if (timed && left > 0) {
        relays[channel] = relays[channel].copyWith(autoOffAt: now.add(Duration(seconds: left)));
      } else if (!timed || item['remainingSeconds'] != null) {
        relays[channel] = relays[channel].copyWith(clearAutoOff: true);
      }
    }
  }

  void _applyAccessories(dynamic raw) {
    if (raw is! List) {
      return;
    }
    accessories = raw
        .whereType<Map>()
        .map(AccessoryManifest.fromJson)
        .where((item) => item.portId.isNotEmpty)
        .toList(growable: false);
  }

  void _resizeRelays(int count) {
    if (count < relays.length) {
      relays.removeRange(count, relays.length);
      return;
    }

    while (relays.length < count) {
      final channel = relays.length;
      relays.add(
        RelayViewState(
          channel: channel,
          name: 'Relay ${channel + 1}',
          on: false,
        ),
      );
    }
  }

  void _applyRelayList(dynamic raw) {
    if (raw is! List) {
      return;
    }

    for (final item in raw) {
      if (item is! Map) {
        continue;
      }

      final channel = _toInt(item['channel']);
      if (channel == null || channel < 0) {
        continue;
      }

      if (relays.length <= channel) {
        _resizeRelays(channel + 1);
      }

      relays[channel] = relays[channel].copyWith(
        name: _textOrNull(item['name']),
        on: item['on'] == true,
        overrideActive: item['overrideActive'] == true,
      );
    }
  }

  void _addLog(String message) {
    final timestamp = DateTime.now();
    final formatted = '${_formatTime(timestamp)}  $message';
    logs.insert(0, formatted);
    _logEntries.insert(
      0,
      ControllerLogEntry(
        id: '${timestamp.microsecondsSinceEpoch}-${_nextLogSequence++}',
        message: formatted,
        timestamp: timestamp,
      ),
    );
    if (logs.length > 100) {
      logs.removeRange(100, logs.length);
    }
    if (_logEntries.length > 100) {
      _logEntries.removeRange(100, _logEntries.length);
    }
  }

  void clearLogs() {
    logs.clear();
    _logEntries.clear();
    _notify();
  }

  void _notify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  static String _formatTime(DateTime value) {
    String twoDigits(int number) => number.toString().padLeft(2, '0');
    return '${twoDigits(value.hour)}:'
        '${twoDigits(value.minute)}:'
        '${twoDigits(value.second)}';
  }

  static String? _textOrNull(dynamic value) {
    if (value == null) return null;
    final text = value.toString().trim();
    return text.isEmpty ? null : text;
  }

  static double? _toDouble(dynamic value) {
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value);
    return null;
  }

  static int? _toInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value);
    return null;
  }

  @override
  void dispose() {
    _disposed = true;
    boxRoute?.removeListener(_onRouteChanged);
    _connectionGeneration++;
    _pollingEnabled = false;
    _pollTimer?.cancel();
    _http.close();
    super.dispose();
  }
}
