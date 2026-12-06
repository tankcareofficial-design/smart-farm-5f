import 'cloud_tunnel.dart';

/// กล่องที่เปิดจาก "ฟาร์มของฉัน" (ผูกกับบัญชี)
/// แอปเดิมใช้ข้อมูลนี้เลือกเส้นทางเอง: ในบ้านคุยตรง นอกบ้านผ่านอินเทอร์เน็ต
class BoxLink {
  const BoxLink({
    required this.deviceId,
    required this.name,
    required this.localBases,
    this.transport,
    this.markLive,
    this.rename,
  });

  final String deviceId;
  final String name;

  /// ที่อยู่ในบ้านที่อาจเจอกล่อง (IP ที่กล่องรายงาน, ที่เคยใช้, Wi-Fi ของกล่องเอง)
  final List<String> localBases;

  /// ท่อผ่านอินเทอร์เน็ต (null = ใช้ได้เฉพาะในบ้าน)
  final TunnelTransport? transport;
  final Future<void> Function()? markLive;

  /// เปลี่ยนชื่อกล่องในบัญชี (ชื่อเดียวกับการ์ดในฟาร์มของฉัน)
  final Future<void> Function(String name)? rename;
}
