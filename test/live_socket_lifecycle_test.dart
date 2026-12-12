import 'package:flettra_mobile/src/services/live_socket.dart';
import 'package:flettra_mobile/src/utils/chat_merge.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('liveSocketWantedIn', () {
    test('leaves on paused and detached, returns on resumed', () {
      expect(liveSocketWantedIn(AppLifecycleState.paused), isFalse);
      expect(liveSocketWantedIn(AppLifecycleState.detached), isFalse);
      expect(liveSocketWantedIn(AppLifecycleState.resumed), isTrue);
    });

    test('stays as it is for the shade, dialogs and the app switcher', () {
      expect(liveSocketWantedIn(AppLifecycleState.inactive), isNull);
      expect(liveSocketWantedIn(AppLifecycleState.hidden), isNull);
    });
  });

  group('LiveSocket.leaveWhileAway', () {
    late LiveSocket live;

    setUp(() {
      final socket = io.io('http://127.0.0.1:9', <String, dynamic>{
        'transports': ['websocket'],
        'autoConnect': false,
        'forceNew': true,
      });
      live = LiveSocket.forTest(socket)..leaveWhileAway();
    });

    tearDown(() => live.close());

    test('goes away when the app is paused, not when it is inactive', () {
      live.didChangeAppLifecycleState(AppLifecycleState.inactive);
      expect(live.away, isFalse);

      live.didChangeAppLifecycleState(AppLifecycleState.paused);
      expect(live.away, isTrue);
      expect(live.connected, isFalse);

      // Pausing twice changes nothing.
      live.pause();
      expect(live.away, isTrue);
    });

    test('a detached app goes away too', () {
      live.didChangeAppLifecycleState(AppLifecycleState.detached);
      expect(live.away, isTrue);
    });
  });

  group('mergeChatHistory', () {
    Map<String, dynamic> msg(String id, String at) =>
        {'id': id, 'content': id, 'createdAt': at};

    test('keeps a message that came in while the history loaded, once', () {
      final history = [msg('a', '2026-12-11T10:00:00Z'), msg('b', '2026-12-11T10:01:00Z')];
      final current = [
        msg('a', '2026-12-11T10:00:00Z'),
        msg('b', '2026-12-11T10:01:00Z'),
        msg('c', '2026-12-11T10:02:00Z'),
      ];
      final merged = mergeChatHistory(history, current);
      expect(merged.map((m) => m['id']), ['a', 'b', 'c']);
    });

    test('drops pending bubbles and older messages the history left out', () {
      final history = [msg('b', '2026-12-11T10:01:00Z')];
      final current = [
        msg('old', '2026-12-11T09:00:00Z'),
        {'_pending': true, 'content': 'hi'},
      ];
      expect(mergeChatHistory(history, current).map((m) => m['id']), ['b']);
    });

    test('chatHasMessage matches on id only', () {
      final list = [msg('a', '2026-12-11T10:00:00Z')];
      expect(chatHasMessage(list, {'id': 'a'}), isTrue);
      expect(chatHasMessage(list, {'id': 'z'}), isFalse);
      expect(chatHasMessage(list, {'content': 'a'}), isFalse);
    });
  });
}
