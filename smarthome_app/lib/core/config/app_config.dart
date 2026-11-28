import 'package:flutter/foundation.dart';

class AppConfig {
  static const String _apiBaseUrl = String.fromEnvironment('API_BASE_URL');
  static const String _wsUrl = String.fromEnvironment('WS_URL');
  static const String _mediaBaseUrl = String.fromEnvironment('MEDIA_BASE_URL');

  /// The project's Cloudflare Tunnel (docs/cloudflare-tunnel.md): what a
  /// phone or the Android emulator uses when no address is given at build
  /// time, so a plain `flutter run` works anywhere with internet. Keep in step
  /// with `config/cloudflare.json`.
  static const String tunnelApiUrl = 'https://api-datn.lamnguyenxuan.id.vn';
  static const String tunnelWsUrl = 'wss://ws-datn.lamnguyenxuan.id.vn/ws';

  /// Camera video through the tunnel takes the private route of the media
  /// relay, open only while Cloudflare WARP is on (docs/cloudflare-tunnel.md).
  static const String tunnelMediaUrl = 'http://10.250.0.2:8090';

  /// Android and iOS without API_BASE_URL go through the tunnel.
  static bool get _tunnelByDefault =>
      _apiBaseUrl.isEmpty &&
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  /// API Gateway address.
  ///
  /// - Android / iOS (phone or emulator) without a define: the tunnel.
  /// - Another server: `--dart-define=API_BASE_URL=…`, e.g.
  ///   `http://10.0.2.2:3000` (the emulator's name for its computer) or
  ///   `http://<IP of the computer>:3000` on the same Wi-Fi.
  /// - Web / desktop without a define: `localhost`.
  static String get baseUrl {
    if (_apiBaseUrl.isNotEmpty) return _apiBaseUrl;
    if (_tunnelByDefault) return tunnelApiUrl;
    return 'http://localhost:3000';
  }

  /// Realtime WebSocket; empty = derived from [baseUrl] (port 3001, `/ws`).
  static String get wsUrl {
    if (_wsUrl.isNotEmpty) return _wsUrl;
    return _tunnelByDefault ? tunnelWsUrl : '';
  }

  /// Where this phone reaches camera video, when that differs from what the
  /// server publishes (MEDIA_BASE_URL, or the tunnel's private route).
  static String get _mediaBase {
    if (_mediaBaseUrl.isNotEmpty) return _mediaBaseUrl;
    return _tunnelByDefault ? tunnelMediaUrl : '';
  }

  static const _loopbackHosts = {'localhost', '127.0.0.1', '::1'};

  /// A development server publishes service URLs (camera video) as
  /// `localhost`, which on a phone or emulator is the phone itself. When the
  /// app reaches the API through another host, the service is on that same
  /// computer, so use that host. Real addresses are returned unchanged.
  static String reachableUrl(String url) {
    final target = Uri.tryParse(url);
    final api = Uri.tryParse(baseUrl);
    if (target == null || api == null) return url;
    if (!_loopbackHosts.contains(target.host) || _loopbackHosts.contains(api.host)) {
      return url;
    }
    return target.replace(host: api.host).toString();
  }

  /// A camera video URL from the server, made reachable from this phone:
  /// MEDIA_BASE_URL's scheme, host and port when set, else [reachableUrl].
  static String mediaUrl(String url) {
    final mediaBase = _mediaBase;
    final base = Uri.tryParse(mediaBase);
    final target = Uri.tryParse(url);
    if (mediaBase.isEmpty || base == null || target == null || !base.hasAuthority) {
      return reachableUrl(url);
    }
    return target.replace(scheme: base.scheme, host: base.host, port: base.port).toString();
  }

  /// Time zone of scene schedules (IANA name). The app is used in Viet Nam;
  /// override with --dart-define=APP_TIME_ZONE=… elsewhere.
  static const String timeZone =
      String.fromEnvironment('APP_TIME_ZONE', defaultValue: 'Asia/Ho_Chi_Minh');

  /// Shown in "Giới thiệu"; keep in step with `version:` in pubspec.yaml.
  static const String appVersion = '1.0.0';
}
