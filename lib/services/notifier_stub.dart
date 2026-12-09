import 'package:permission_handler/permission_handler.dart';

/// Notification permission on Android (and other non-web platforms).
/// The alarm plugin shows the alarm notification itself; this class only
/// asks for the permission and remembers the answer.
class Notifier {
  static String _permission = 'default';

  /// 'granted', 'denied', 'default' or 'unsupported'
  static String get permission => _permission;

  /// Reads the current permission (call once when the app starts).
  static Future<void> refresh() async {
    try {
      _permission = _toText(await Permission.notification.status);
    } catch (e) {
      _permission = 'unsupported';
    }
  }

  static Future<String> requestPermission() async {
    try {
      _permission = _toText(await Permission.notification.request());
    } catch (e) {
      _permission = 'unsupported';
    }
    return _permission;
  }

  /// The alarm plugin shows the notification, so nothing to do here.
  static void show(String title, String body) {}

  static String _toText(PermissionStatus status) {
    if (status.isGranted || status.isLimited || status.isProvisional) {
      return 'granted';
    }
    if (status.isPermanentlyDenied) return 'denied';
    return 'default'; // not answered yet, or can still be asked again
  }
}
