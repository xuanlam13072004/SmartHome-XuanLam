import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:smarthome_app/core/network/websocket_client.dart';
import 'package:smarthome_app/features/auth/repositories/auth_repository.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

class _Auth implements IAuthRepository {
  @override
  Future<String?> getValidToken() async => 'token';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// One connection to the realtime server, driven by the test.
class _Socket implements WebSocketChannel {
  final _incoming = StreamController<dynamic>();
  final _out = _Sink();

  List<String> get sent => _out.sent;

  void receive(Map<String, Object?> message) => _incoming.add(jsonEncode(message));

  /// The network is gone (server off, no signal).
  void fail() => _incoming.addError(StateError('network is unreachable'));

  @override
  Stream<dynamic> get stream => _incoming.stream;

  @override
  WebSocketSink get sink => _out;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Sink implements WebSocketSink {
  final sent = <String>[];

  @override
  void add(dynamic data) => sent.add('$data');

  @override
  Future<void> close([int? closeCode, String? closeReason]) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A client whose connections are [sockets], newest last.
(WebSocketClient, List<_Socket>) _client() {
  final sockets = <_Socket>[];
  final client = WebSocketClient(
    url: 'ws://home.test/ws',
    authRepository: _Auth(),
    open: (_) {
      sockets.add(_Socket());
      return sockets.last;
    },
  );
  return (client, sockets);
}

Future<void> _signIn(WidgetTester tester, WebSocketClient client, List<_Socket> sockets) async {
  unawaited(client.connect());
  await tester.pump();
  expect(sockets.last.sent.last, contains('"auth"'));
  sockets.last.receive({'event': 'auth_success'});
  await tester.pump();
  expect(client.currentStatus, ConnectionStatus.connected);
}

void main() {
  group('Coming back to the app (item 7)', () {
    testWidgets('a connection that died while the phone slept is opened again at once', (tester) async {
      final (client, sockets) = _client();
      await _signIn(tester, client, sockets);

      // Nobody told the app the connection is gone: the server stays silent.
      client.wake();
      expect(sockets.single.sent.last, contains('"ping"'));
      await tester.pump(WebSocketClient.wakeTimeout + const Duration(milliseconds: 100));
      expect(client.currentStatus, ConnectionStatus.disconnected);
      await tester.pump(const Duration(seconds: 1));
      expect(sockets, hasLength(2), reason: 'a new connection seconds after coming back, not up to 30 s');

      sockets.last.receive({'event': 'auth_success'});
      await tester.pump();
      expect(client.currentStatus, ConnectionStatus.connected);
      await client.dispose();
    });

    testWidgets('a connection that answers is kept', (tester) async {
      final (client, sockets) = _client();
      await _signIn(tester, client, sockets);

      client.wake();
      sockets.single.receive({'event': 'pong'});
      await tester.pump(WebSocketClient.wakeTimeout * 2);

      expect(client.currentStatus, ConnectionStatus.connected);
      expect(sockets, hasLength(1));
      await client.dispose();
    });

    testWidgets('waiting to retry after failures: tries again at once', (tester) async {
      final (client, sockets) = _client();
      unawaited(client.connect());
      await tester.pump();
      // Server off: each try fails and the next waits longer (1 s, 2 s, 4 s…).
      sockets.last.fail();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      sockets.last.fail();
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      sockets.last.fail();
      await tester.pump();
      expect(sockets, hasLength(3));
      expect(client.currentStatus, ConnectionStatus.disconnected);

      client.wake();
      await tester.pump();
      expect(sockets, hasLength(4), reason: 'not after the 4 s wait');
      sockets.last.receive({'event': 'auth_success'});
      await tester.pump();
      expect(client.currentStatus, ConnectionStatus.connected);

      await tester.pump(const Duration(seconds: 5));
      expect(sockets, hasLength(4), reason: 'the old retry was cancelled');
      await client.dispose();
    });

    testWidgets('signed out: coming back opens nothing', (tester) async {
      final (client, sockets) = _client();
      await _signIn(tester, client, sockets);
      client.disconnect();

      client.wake();
      await tester.pump(const Duration(seconds: 2));

      expect(sockets, hasLength(1));
      expect(client.currentStatus, ConnectionStatus.disconnected);
      await client.dispose();
    });
  });
}
