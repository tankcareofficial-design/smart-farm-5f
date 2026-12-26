import 'auth_service.dart';
import 'esp32_http_service.dart';

/// สถานะกล่องที่กล่องรายงานขึ้นคลาวด์ (Firestore devices/{id}) — อ่านอย่างเดียว
class CloudDevice {
  const CloudDevice({
    required this.id,
    required this.name,
    this.lastSeen,
    this.relayMask = 0,
    this.emergency = false,
    this.soil,
    this.temp,
    this.hum,
    this.water,
    this.volts,
    this.firmware = '',
    this.ip = '',
    this.ackId = '',
    this.ackOk = false,
    this.ackReason = '',
  });

  /// กล่องส่ง heartbeat ทุก 1 นาที เกิน 3 นาทีถือว่าออฟไลน์
  static const offlineAfter = Duration(minutes: 3);

  final String id;
  final String name;
  final DateTime? lastSeen;
  final int relayMask;
  final bool emergency;
  final double? soil;
  final double? temp;
  final double? hum;

  /// ระดับน้ำในถัง % และแรงดันไฟเลี้ยง (null = ไม่ได้ต่อเซ็นเซอร์ หรือกล่องรุ่นเก่า)
  final double? water;
  final double? volts;
  final String firmware;

  /// IP ในบ้าน ('' ถ้ายังไม่รู้)
  final String ip;

  /// คำตอบล่าสุดของกล่องต่อคำสั่งจากแอป (ack.id ตรงกับรหัสที่แอปส่ง)
  final String ackId;
  final bool ackOk;
  final String ackReason;

  bool get hasReported => lastSeen != null;

  bool isOnline(DateTime now) =>
      lastSeen != null && now.difference(lastSeen!) < offlineAfter;

  /// channel เริ่มที่ 0 (CH1)
  bool relayOn(int channel) => (relayMask >> channel) & 1 == 1;

  static double? _num(Object? v) => v is num ? v.toDouble() : null;

  /// [lastSeen] แปลงจาก Timestamp ของ Firestore แล้ว (แยกไว้ให้เทสต์ได้โดยไม่ต้องมี Firebase)
  factory CloudDevice.fromMap(
    String id,
    Map<String, dynamic> m, {
    DateTime? lastSeen,
  }) {
    final name = (m['name'] is String && (m['name'] as String).trim().isNotEmpty)
        ? (m['name'] as String).trim()
        : id;
    final relays = m['relays'];
    final ack = m['ack'];
    final ext = m['ext'];
    return CloudDevice(
      id: id,
      name: name,
      lastSeen: lastSeen,
      relayMask: relays is num ? relays.toInt() & 0xFF : 0,
      emergency: m['emergency'] == true,
      soil: _num(m['soil']),
      temp: _num(m['temp']),
      hum: _num(m['hum']),
      water: ext is Map ? _num(ext['water']) : null,
      volts: ext is Map ? _num(ext['volts']) : null,
      firmware: m['fw'] is String ? m['fw'] as String : '',
      ip: m['ip'] is String ? m['ip'] as String : '',
      ackId: ack is Map && ack['id'] is String ? ack['id'] as String : '',
      ackOk: ack is Map && ack['ok'] == true,
      ackReason: ack is Map && ack['reason'] is String ? ack['reason'] as String : '',
    );
  }
}

/// บัญชีเฉพาะของกล่อง (สร้างใหม่ทุกครั้งที่เชื่อม) — ส่งให้กล่องครั้งเดียว แอปไม่เก็บไว้
class DeviceLogin {
  const DeviceLogin({
    required this.uid,
    required this.email,
    required this.password,
    required this.apiKey,
    required this.projectId,
  });
  final String uid;
  final String email;
  final String password;
  final String apiKey;
  final String projectId;
}

/// ส่วนคลาวด์ (ใช้ร่วมกับ [AuthService] ที่ล็อกอินแล้ว)
abstract class CloudFarmService {
  /// กล่องที่ผูกกับบัญชี [uid] (อัปเดตสด)
  Stream<List<CloudDevice>> watchMine(String uid);

  /// สร้างบัญชีให้กล่อง (ไม่ทำให้ผู้ใช้หลุดจากระบบ)
  Future<DeviceLogin> createDeviceLogin(String deviceId);

  /// ผูกกล่องกับบัญชีที่ล็อกอินอยู่ (เชื่อมซ้ำได้ จะเปลี่ยนเป็นบัญชีกล่องใหม่)
  Future<void> claim({
    required String deviceId,
    required String deviceUid,
    required String name,
  });

  /// เปลี่ยนชื่อกล่อง (เจ้าของ)
  Future<void> rename(String deviceId, String name);

  /// ยกเลิกการเชื่อม (ลบเอกสาร กล่องจะเขียนต่อไม่ได้)
  Future<void> unlink(String deviceId);

  /// สั่งรีเลย์ผ่านอินเทอร์เน็ต (ช่อง 0-7) [seconds] 30-3600 คืนรหัสคำสั่ง
  /// กล่องตอบกลับที่ [CloudDevice.ackId] ต้องออนไลน์ตอนส่ง (ไม่เก็บคิวไว้ส่งทีหลัง)
  Future<String> sendRelay({
    required String deviceId,
    required int channel,
    required bool on,
    required int seconds,
  });

  /// บอกกล่องว่าเปิดแอปอยู่ ให้กล่องรับคำสั่งเร็วขึ้น เรียกซ้ำทุก ~45 วินาที
  Future<void> markLive(String deviceId);
}

/// ส่วนที่คุยกับกล่องตอนอยู่ใกล้ (แยกไว้ให้เทสต์ได้)
abstract class CloudBoxApi {
  Future<String> readDeviceId();
  Future<void> configure(DeviceLogin login);
}

class Esp32CloudBox implements CloudBoxApi {
  Esp32CloudBox(this.http);
  final Esp32HttpService http;

  @override
  Future<String> readDeviceId() async {
    try {
      final s = await http.getState();
      return (s['deviceId'] ?? '').toString();
    } catch (_) {
      throw const AuthFailure('box-unreachable');
    }
  }

  @override
  Future<void> configure(DeviceLogin login) async {
    try {
      await http.configureCloud(
        apiKey: login.apiKey,
        projectId: login.projectId,
        email: login.email,
        password: login.password,
      );
    } on Esp32HttpException catch (e) {
      // 404 = เฟิร์มแวร์เก่ายังไม่มีระบบคลาวด์
      if (e.statusCode == 404) throw const AuthFailure('box-old-firmware');
      throw AuthFailure('box-rejected', e.errorCode ?? '');
    } catch (_) {
      throw const AuthFailure('box-unreachable');
    }
  }
}

final _deviceIdPattern = RegExp(r'^sf-[0-9A-F]{12}$');

bool isValidDeviceId(String id) => _deviceIdPattern.hasMatch(id);

/// เชื่อมกล่องที่ต่ออยู่ตอนนี้เข้ากับบัญชี: อ่านรหัสกล่อง -> สร้างบัญชีกล่อง -> ผูก -> ส่งค่าให้กล่อง
/// คืนรหัสกล่อง; ผิดพลาดจะโยน [AuthFailure]
Future<String> linkController({
  required CloudFarmService cloud,
  required CloudBoxApi box,
  required String name,
}) async {
  final id = await box.readDeviceId();
  if (!isValidDeviceId(id)) throw const AuthFailure('box-unreachable');
  final login = await cloud.createDeviceLogin(id);
  await cloud.claim(deviceId: id, deviceUid: login.uid, name: name.trim());
  await box.configure(login);
  return id;
}
