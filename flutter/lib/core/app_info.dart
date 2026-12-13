/// ต้องตรงกับ `version:` ใน pubspec.yaml (เทสต์ app_info_test.dart ตรวจให้ทุกครั้งที่ CI รัน)
class AppInfo {
  const AppInfo._();

  static const String name = 'Smartfarm+';
  static const String version = '0.9.17';
  static const int buildNumber = 156;
  static const String edition = 'R8.18 Cloud';
  static const String fullVersion = 'Version $version ($buildNumber) • $edition';
}
