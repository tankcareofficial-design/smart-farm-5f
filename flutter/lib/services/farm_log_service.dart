import 'esp32_http_service.dart';

/// สรุปข้อมูลที่กล่องบันทึกไว้ (สำหรับเทรน AI รดน้ำ)
class FarmLogInfo {
  const FarmLogInfo({
    required this.available,
    required this.bytes,
    required this.oldBytes,
    required this.intervalSec,
    required this.error,
  });

  factory FarmLogInfo.fromJson(Map<String, dynamic> j) => FarmLogInfo(
    available: j['ok'] == true,
    bytes: (j['bytes'] as num?)?.toInt() ?? 0,
    oldBytes: (j['oldBytes'] as num?)?.toInt() ?? 0,
    intervalSec: (j['intervalSec'] as num?)?.toInt() ?? 600,
    error: (j['error'] as String?) ?? '',
  );

  final bool available;
  final int bytes;
  final int oldBytes;
  final int intervalSec;
  final String error;

  /// ประมาณจำนวนวันที่บันทึกแล้ว (แถวละ ~55 ไบต์)
  double get approxDays {
    final rows = (bytes + oldBytes) / 55.0;
    return rows * intervalSec / 86400.0;
  }
}

/// ดาวน์โหลดไฟล์บันทึกทีละส่วน (ใช้ได้ทั้งในบ้านและผ่านอินเทอร์เน็ต)
class FarmLogService {
  FarmLogService(this._http);
  final Esp32HttpService _http;

  Future<FarmLogInfo> info() async =>
      FarmLogInfo.fromJson(await _http.getLogInfo());

  Future<String> _readFile(int file, void Function(int done)? onBytes) async {
    final out = StringBuffer();
    var offset = 0;
    while (true) {
      final Map<String, dynamic> j;
      try {
        j = await _http.getLogChunk(file: file, offset: offset);
      } on Esp32HttpException catch (e) {
        if (offset == 0 && (e.statusCode == 404 || e.errorCode == 'no_log')) {
          return '';
        }
        rethrow;
      }
      final data = (j['data'] as String?) ?? '';
      out.write(data);
      final next = (j['next'] as num?)?.toInt() ?? offset + data.length;
      onBytes?.call(data.length);
      if (j['eof'] == true || data.isEmpty || next <= offset) break;
      offset = next;
    }
    return out.toString();
  }

  /// รวมชุดเก่า + ชุดปัจจุบันเป็น CSV เดียว (หัวตารางชุดเดียว)
  Future<String> download({void Function(int done, int total)? progress}) async {
    final inf = await info();
    final total = inf.bytes + inf.oldBytes;
    var done = 0;
    void tick(int n) {
      done += n;
      progress?.call(done, total);
    }

    final old = inf.oldBytes > 0 ? await _readFile(1, tick) : '';
    final cur = await _readFile(0, tick);
    if (old.isEmpty) return cur;
    return old + stripHeader(cur);
  }

  Future<void> clear() async {
    await _http.clearLog();
  }

  /// ตัดบรรทัดหัวตาราง (ขึ้นต้น # และบรรทัดชื่อคอลัมน์ t,...) ออก
  static String stripHeader(String csv) {
    final lines = csv.split('\n');
    var i = 0;
    while (i < lines.length &&
        (lines[i].startsWith('#') || lines[i].startsWith('t,'))) {
      i++;
    }
    return lines.sublist(i).join('\n');
  }
}
