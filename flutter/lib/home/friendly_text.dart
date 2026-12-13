/// แปลงข้อความเหตุการณ์ภาษาเทคนิคเป็นภาษาง่าย ๆ (ฟังก์ชันล้วน ทดสอบได้)
library;

final RegExp _stamp = RegExp(r'^(\d{2}:\d{2}:\d{2})\s+(.*)$', dotAll: true);

String friendlyEventText(String raw, {required bool thai}) {
  String t(String th, String en) => thai ? th : en;
  final m = _stamp.firstMatch(raw);
  final time = m?.group(1);
  final body = (m?.group(2) ?? raw).trim();
  String say;
  if (body.startsWith('ROUTE LOCAL')) {
    say = t('เชื่อมต่อผ่าน WiFi ในบ้าน', 'Connected over home Wi-Fi');
  } else if (body.startsWith('ROUTE CLOUD')) {
    say = t('เชื่อมต่อผ่านอินเทอร์เน็ต', 'Connected over the internet');
  } else if (body.contains('TimeoutException')) {
    say = t('ติดต่อกล่องไม่ได้ กล่องไม่ตอบกลับ', 'Box not answering (timed out)');
  } else if (body.contains('SocketException') || body.contains('ClientException')) {
    say = t('ต่อเครือข่ายไม่ได้ ตรวจ WiFi หรืออินเทอร์เน็ต', 'No network — check Wi-Fi or internet');
  } else if (body.startsWith('CONNECT ERROR') || body.startsWith('CONNECT STATE DEGRADED') || body.startsWith('STATE DEGRADED')) {
    say = t('ติดต่อกล่องไม่สำเร็จ', 'Could not reach the box');
  } else if (body.startsWith('CONNECT ')) {
    say = t('กำลังเชื่อมต่อกล่อง', 'Connecting to the box');
  } else {
    say = body;
  }
  return time == null ? say : '$time  $say';
}

/// ข้อความสถานะบรรทัดล่าง เช่น "เชื่อมต่อไม่สำเร็จ: ... TimeoutException ..."
String friendlyStatusText(String raw, {required bool thai}) {
  if (raw.contains('TimeoutException')) {
    return thai ? 'เชื่อมต่อไม่สำเร็จ: กล่องไม่ตอบกลับ' : 'Connection failed: the box is not answering';
  }
  if (raw.contains('SocketException') || raw.contains('ClientException')) {
    return thai ? 'เชื่อมต่อไม่สำเร็จ: ต่อเครือข่ายไม่ได้' : 'Connection failed: no network';
  }
  return raw;
}
