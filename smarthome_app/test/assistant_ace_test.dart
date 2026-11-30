import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:smarthome_app/core/core.dart';
import 'package:smarthome_app/core/widgets/widgets.dart';
import 'package:smarthome_app/domain/models/device_model.dart';
import 'package:smarthome_app/features/assistant/ace_texts.dart';
import 'package:smarthome_app/features/assistant/data/assistant_models.dart';
import 'package:smarthome_app/features/assistant/widgets/ace_input.dart';
import 'package:smarthome_app/features/assistant/widgets/ace_orb.dart';
import 'package:smarthome_app/features/assistant/widgets/ace_welcome.dart';
import 'package:smarthome_app/features/assistant/widgets/chat_bubble.dart';
import 'package:smarthome_app/features/dashboard/widgets/home_hero_card.dart' show HomeSummary;
import 'package:smarthome_app/features/products/product_ui_profile.dart';

var _macs = 0;

DeviceModel _device(String name, String profile) {
  _macs += 1;
  return DeviceModel(
    mac: 'AA:BB:CC:00:00:${_macs.toRadixString(16).padLeft(2, '0').toUpperCase()}',
    ownerId: 'owner',
    name: name,
    productId: 'prod_$profile',
    uiProfile: profile,
    icon: Icons.devices_other,
    status: DeviceStatus.online,
    rawState: const {},
    diagnostics: const {},
    capabilities: const [],
  );
}

final _home = [
  _device('Cửa chính', ProductUiProfile.entranceController),
  _device('Mái che sân sau', ProductUiProfile.roofController),
  _device('Tưới vườn', ProductUiProfile.irrigationManager),
];

const _summary = HomeSummary(total: 3, online: 3, offline: 0, alarms: 0, attention: 0, hubs: 1);

/// [child] on a phone of [width] px; [still]: the system asks for less motion.
Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  double width = 390,
  Brightness brightness = Brightness.light,
  bool still = true,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 844);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: brightness == Brightness.dark ? AppTheme.dark : AppTheme.light,
      builder: (context, app) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: still),
        child: app!,
      ),
      home: child,
    ),
  );
}

void main() {
  group('Ace in words', () {
    test('greets by the hour, with the given name when it is known', () {
      DateTime at(int hour) => DateTime(2026, 11, 30, hour, 15);
      expect(aceGreeting(at(7), 'Nguyễn Xuân Lâm'), 'Chào buổi sáng, Lâm!');
      expect(aceGreeting(at(12), 'Lâm'), 'Chào buổi trưa, Lâm!');
      expect(aceGreeting(at(16), '  Trần  Thị   Mai '), 'Chào buổi chiều, Mai!');
      expect(aceGreeting(at(21), null), 'Chào buổi tối!');
      expect(aceGreeting(at(2), 'Lâm'), 'Chào Lâm!');
      expect(aceGreeting(at(2), '   '), 'Xin chào!');
    });

    test('says its name "ây s" when reading aloud, and changes nothing else', () {
      expect(speakable('Mình là Ace, trợ lý nhà của bạn.'), 'Mình là $aceSpokenName, trợ lý nhà của bạn.');
      expect(speakable('ACE ơi'), '$aceSpokenName ơi');
      expect(speakable('Máy Acer và chữ race giữ nguyên'), 'Máy Acer và chữ race giữ nguyên');
    });

    test('suggests what fits the devices the user has, four at most', () {
      final afternoon = DateTime(2026, 11, 30, 16, 20);
      expect(aceSuggestions(devices: _home, weather: true, now: afternoon).map((item) => item.text), [
        'Cửa chính đã khóa chưa?',
        'Chiều nay có mưa không?',
        'Đóng mái che',
        'Tưới vườn 10 phút',
      ]);
      final doors = [
        _device('Cửa chính', ProductUiProfile.entranceController),
        _device('Cửa sau', ProductUiProfile.entranceController),
      ];
      final night = aceSuggestions(devices: doors, weather: false, now: DateTime(2026, 11, 30, 22));
      expect(night.map((item) => item.text), contains('Các cửa đã khóa hết chưa?'));
      expect(night.map((item) => item.text), contains('Mỗi tối 10 giờ khóa cửa'));
      final empty = aceSuggestions(devices: const [], weather: false, now: afternoon);
      expect(empty, hasLength(4));
      expect(empty.first.text, 'Mình nên dùng gói trợ lý nào?');
      expect(aceSuggestions(devices: const [], weather: true, now: DateTime(2026, 11, 30, 23)).first.text,
          'Ngày mai có mưa không?');
    });

    test("a command shows its device's icon", () {
      expect(actionLook('device', 'Mái che sân sau', _home).icon, Icons.umbrella_rounded);
      expect(actionLook('device', 'Cửa chính', _home).icon, LucideIcons.lock);
      expect(actionLook('scene', 'Đi ngủ', _home).icon, Icons.play_arrow_rounded);
      expect(actionLook('device', 'Không có thiết bị này', _home).icon, LucideIcons.box);
    });
  });

  group('Ace on screen', () {
    for (final brightness in Brightness.values) {
      for (final width in [320.0, 375.0, 414.0]) {
        testWidgets('the welcome fits at ${width.toInt()} px (${brightness.name})', (tester) async {
          final picked = <String>[];
          await _pump(
            tester,
            Scaffold(
              body: AceWelcome(
                greeting: 'Chào buổi chiều, Lâm!',
                suggestions: aceSuggestions(devices: _home, weather: true, now: DateTime(2026, 11, 30, 16, 20)),
                home: _summary,
                onPick: picked.add,
              ),
            ),
            width: width,
            brightness: brightness,
          );
          expect(tester.takeException(), isNull);
          expect(find.text('Chào buổi chiều, Lâm!'), findsOneWidget);
          expect(find.textContaining('Gọi Ace hay trợ lý đều được'), findsOneWidget);
          await tester.tap(find.textContaining('3/3 thiết bị trực tuyến'));
          await tester.tap(find.text('Đóng mái che'));
          await tester.ensureVisible(find.text(AceWelcome.askWhat));
          await tester.pump();
          await tester.tap(find.text(AceWelcome.askWhat));
          expect(picked, [AceWelcome.askHome, 'Đóng mái che', AceWelcome.askWhat]);
        });
      }
    }

    testWidgets('the round button is the microphone until something is typed', (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      var sent = 0;
      var mic = 0;
      await _pump(
        tester,
        Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: AceInputBar(controller: controller, busy: false, onSend: () => sent++, onMic: () => mic++),
          ),
        ),
      );
      await tester.tap(find.byTooltip('Nói với Ace'));
      await tester.enterText(find.byType(TextField), 'Khóa cửa chính');
      // A frame starts the switch, the next ends it, and one more drops the microphone.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(find.byTooltip('Nói với Ace'), findsNothing);
      await tester.tap(find.byTooltip('Gửi'));
      expect((mic, sent), (1, 1));
    });

    testWidgets('the listening panel shows the time and offers to cancel or send', (tester) async {
      final levels = StreamController<double>.broadcast();
      addTearDown(levels.close);
      var cancelled = 0;
      var sent = 0;
      await _pump(
        tester,
        Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: AceListeningPanel(
              elapsed: const Duration(seconds: 3),
              limit: const Duration(seconds: 10),
              levels: levels.stream,
              onCancel: () => cancelled++,
              onSend: () => sent++,
            ),
          ),
        ),
        width: 320,
      );
      levels.add(0.8);
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull);
      expect(find.text('0:03'), findsOneWidget);
      expect(find.text('0:10'), findsOneWidget);
      await tester.tap(find.text('Hủy'));
      await tester.tap(find.text('Gửi câu nói'));
      expect((cancelled, sent), (1, 1));
    });

    for (final brightness in Brightness.values) {
      testWidgets('commands show their device and status; one waiting can be confirmed (${brightness.name})',
          (tester) async {
        final confirmed = <String>[];
        await _pump(
          tester,
          Scaffold(
            body: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const ChatBubble(
                  fromUser: true,
                  text: 'Ace ơi, đóng mái che rồi mở khóa cửa chính giúp mình',
                  spoken: true,
                ),
                ChatBubble(
                  fromUser: false,
                  text: 'Đã đóng mái che. Mở khóa cửa chính cần mã PIN của cửa.',
                  avatar: const AceOrb(size: 28),
                  actions: const [
                    AssistantAction(kind: 'device', label: 'Đóng mái', target: 'Mái che sân sau', status: 'sent'),
                    AssistantAction(
                      kind: 'device',
                      label: 'Mở khóa',
                      target: 'Cửa chính',
                      status: 'pending',
                      pendingId: 'p1',
                      confirmation: 'device_pin',
                      pinLength: 6,
                    ),
                    AssistantAction(
                      kind: 'scene',
                      label: 'Chạy kịch bản',
                      target: 'Đi ngủ',
                      status: 'failed',
                      reason: 'thiết bị mất kết nối',
                    ),
                  ],
                  options: const ['Cửa chính', 'Cửa sau'],
                  onConfirm: (action) => confirmed.add(action.label),
                  onSpeak: () {},
                  speaking: true,
                  lookOf: (action) => actionLook(action.kind, action.target, _home),
                ),
                const AceThinking(),
              ],
            ),
          ),
          width: 320,
          brightness: brightness,
        );
        expect(tester.takeException(), isNull);
        expect(find.text('Đã gửi'), findsOneWidget);
        expect(find.text('Không được'), findsOneWidget);
        expect(find.text('Đi ngủ · thiết bị mất kết nối'), findsOneWidget);
        expect(find.text('Đang đọc'), findsOneWidget);
        await tester.tap(find.text('Nhập mã PIN'));
        expect(confirmed, ['Mở khóa']);
      });
    }

    testWidgets('Ace stays still when the system asks for less motion, and moves otherwise', (tester) async {
      for (final mood in AceMood.values) {
        await _pump(tester, Center(child: AceOrb(mood: mood)));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: mood.name);
      }
      await _pump(tester, const Center(child: AceOrb(mood: AceMood.thinking)), still: false);
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.binding.hasScheduledFrame, isTrue);
      await _pump(tester, const Center(child: AceOrb(mood: AceMood.sorry)), still: false);
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);
    });
  });
}
