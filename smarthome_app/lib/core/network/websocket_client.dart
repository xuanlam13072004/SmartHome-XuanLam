import 'dart:async';
import 'dart:convert';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:flutter/foundation.dart';
import '../../features/auth/repositories/auth_repository.dart';

enum ConnectionStatus {
  disconnected,
  connecting,
  authenticating,
  connected,
  reconnecting,
  error,
}

class WebSocketClient {
  final String url;
  final IAuthRepository authRepository;

  /// Opens the socket (tests pass a fake).
  final WebSocketChannel Function(Uri url) _open;

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _subscription;

  // Exponential Backoff parameters
  int _reconnectAttempts = 0;
  final int _maxReconnectDelay = 30000; // 30 seconds
  Timer? _reconnectTimer;
  bool _shouldReconnect = false;

  // Ping/Pong parameters
  Timer? _pingTimer;
  Timer? _pongTimeoutTimer;
  final Duration _pingInterval = const Duration(seconds: 20);
  final Duration _pongTimeout = const Duration(seconds: 10);

  /// How long a live connection may take to answer when the app comes back.
  static const Duration wakeTimeout = Duration(seconds: 5);

  // Status Stream
  final _statusController = StreamController<ConnectionStatus>.broadcast();
  Stream<ConnectionStatus> get statusStream => _statusController.stream;
  ConnectionStatus _currentStatus = ConnectionStatus.disconnected;

  // Messages Stream
  final _messageController = StreamController<String>.broadcast();
  Stream<String> get messageStream => _messageController.stream;

  // Pending client messages while the socket is reconnecting.
  final List<String> _pendingQueue = [];

  WebSocketClient({
    required this.url,
    required this.authRepository,
    WebSocketChannel Function(Uri url)? open,
  }) : _open = open ?? WebSocketChannel.connect {
    _updateStatus(ConnectionStatus.disconnected);
  }

  ConnectionStatus get currentStatus => _currentStatus;

  void _updateStatus(ConnectionStatus status) {
    if (_currentStatus != status) {
      _currentStatus = status;
      _statusController.add(status);
    }
  }

  Future<void> connect() async {
    _shouldReconnect = true;
    if (_currentStatus == ConnectionStatus.connected ||
        _currentStatus == ConnectionStatus.connecting ||
        _currentStatus == ConnectionStatus.authenticating) {
      return;
    }

    _updateStatus(_reconnectAttempts == 0
        ? ConnectionStatus.connecting
        : ConnectionStatus.reconnecting);

    try {
      _channel = _open(Uri.parse(url));

      _subscription = _channel!.stream.listen(
        _onMessage,
        onError: _onError,
        onDone: _onDone,
      );

      // Send Auth immediately
      await _authenticate();
    } catch (e) {
      _onError(e);
    }
  }

  Future<void> _authenticate() async {
    _updateStatus(ConnectionStatus.authenticating);
    try {
      // Use getValidToken which checks expiry and auto-refreshes if needed
      final token = await authRepository.getValidToken();
      if (token == null) {
        throw Exception('No valid token available');
      }
      final authMessage = jsonEncode({
        'event': 'auth',
        'payload': {'token': token}
      });
      _channel?.sink.add(authMessage);
    } catch (e) {
      _onError(e);
    }
  }

  void _onMessage(dynamic data) {
    if (data is String) {
      try {
        final decoded = jsonDecode(data);
        final event = decoded['event'];

        if (event == 'pong') {
          _handlePong();
          return;
        } else if (event == 'session_revoked') {
          // This login session was signed out (from another device, a
          // password change or account deletion): stop and return to sign-in.
          _shouldReconnect = false;
          authRepository.expireSession();
          return;
        } else if (event == 'auth_success') {
          _handleAuthSuccess();
          // forward to parser anyway if needed
        }
      } catch (_) {}

      _messageController.add(data);
    }
  }

  void _handleAuthSuccess() {
    _updateStatus(ConnectionStatus.connected);
    _reconnectAttempts = 0;
    _startHeartbeat();
    _flushPendingQueue();
  }

  void _handlePong() {
    _pongTimeoutTimer?.cancel();
  }

  void _startHeartbeat() {
    _stopHeartbeat();
    _pingTimer = Timer.periodic(_pingInterval, (timer) {
      _sendPing();
    });
  }

  void _stopHeartbeat() {
    _pingTimer?.cancel();
    _pongTimeoutTimer?.cancel();
  }

  void _sendPing({Duration? timeout}) {
    if (_currentStatus != ConnectionStatus.connected) return;

    final pingMessage = jsonEncode({'event': 'ping'});
    _channel?.sink.add(pingMessage);

    _pongTimeoutTimer?.cancel();
    _pongTimeoutTimer = Timer(timeout ?? _pongTimeout, () {
      debugPrint('❌ Ping timeout. Reconnecting...');
      _reconnect();
    });
  }

  /// The app is back on screen. A phone that slept may have lost the
  /// connection without being told, and a connection that kept failing may be
  /// waiting up to 30 s before its next try. Check now instead: a live
  /// connection must answer a ping within [wakeTimeout]; a lost one is opened
  /// again at once. Once signed in again the server sends every device's
  /// state, so the screens catch up on what changed meanwhile.
  void wake() {
    if (!_shouldReconnect) return;
    switch (_currentStatus) {
      case ConnectionStatus.connected:
        _sendPing(timeout: wakeTimeout);
      case ConnectionStatus.connecting:
      case ConnectionStatus.authenticating:
      case ConnectionStatus.reconnecting:
        // Already opening.
        break;
      case ConnectionStatus.disconnected:
      case ConnectionStatus.error:
        _reconnectTimer?.cancel();
        _reconnectAttempts = 0;
        connect();
    }
  }

  void sendRaw(String data) {
    if (_currentStatus == ConnectionStatus.connected) {
      _channel?.sink.add(data);
    } else {
      // Enqueue
      _pendingQueue.add(data);
    }
  }

  void _flushPendingQueue() {
    for (final data in _pendingQueue) {
      _channel?.sink.add(data);
    }
    _pendingQueue.clear();
  }

  void _onError(dynamic error) {
    debugPrint('❌ WebSocket Error: $error');
    if (_currentStatus != ConnectionStatus.reconnecting) {
      _updateStatus(ConnectionStatus.error);
    }
    _reconnect();
  }

  void _onDone() {
    debugPrint('🔌 WebSocket connection closed');
    _reconnect();
  }

  void _reconnect() {
    if (!_shouldReconnect) return;
    _stopHeartbeat();
    _subscription?.cancel();
    _channel?.sink.close();

    _updateStatus(ConnectionStatus.disconnected);

    final exponent = _reconnectAttempts > 5 ? 5 : _reconnectAttempts;
    final delay = (1000 * (1 << exponent)).clamp(1000, _maxReconnectDelay);
    _reconnectAttempts++;

    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(Duration(milliseconds: delay), () {
      connect();
    });
  }

  void disconnect() {
    _shouldReconnect = false;
    _reconnectTimer?.cancel();
    _stopHeartbeat();
    _subscription?.cancel();
    _channel?.sink.close();
    _updateStatus(ConnectionStatus.disconnected);
    _reconnectAttempts = 0;
  }

  Future<void> dispose() async {
    disconnect();
    await _statusController.close();
    await _messageController.close();
  }
}
