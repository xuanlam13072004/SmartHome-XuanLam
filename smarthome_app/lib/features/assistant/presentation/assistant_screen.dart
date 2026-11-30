import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons/lucide_icons.dart';

import '../../../core/core.dart';
import '../../../core/navigation/app_routes.dart';
import '../../../core/theme/theme_mode_controller.dart' show localPreferencesProvider;
import '../../../core/utils/app_error_mapper.dart';
import '../../../core/utils/time_format.dart';
import '../../../domain/models/device_model.dart';
import '../../auth/providers/auth_provider.dart';
import '../../dashboard/presentation/capability_actions.dart' show requestAccountPassword, requestDevicePin;
import '../../dashboard/providers/devices_provider.dart';
import '../../dashboard/widgets/home_hero_card.dart' show HomeSummary;
import '../../payments/providers/payments_providers.dart';
import '../../profile/providers/account_providers.dart';
import '../../voice/audio/voice_audio.dart';
import '../../voice/audio/voice_recorder.dart';
import '../../weather/providers/weather_providers.dart';
import '../ace_texts.dart';
import '../data/assistant_models.dart';
import '../providers/assistant_chat.dart';
import '../providers/assistant_providers.dart';
import '../widgets/ace_input.dart';
import '../widgets/ace_orb.dart';
import '../widgets/ace_style.dart';
import '../widgets/ace_welcome.dart';
import '../widgets/chat_bubble.dart';
import '../widgets/chat_order_card.dart';
import '../widgets/draft_card.dart';
import '../widgets/offer_actions.dart';

const _maxRecording = Duration(seconds: 10);

/// Ace, the assistant ("Trợ lý"): chat by typing or speaking. Ace's orb in
/// the bar shows what it is doing (listening, thinking, speaking, done, could
/// not). Commands that change something run through the normal device paths;
/// spoken ones must be the owner's voice; operations the app normally
/// confirms wait for a tap (or the password). Ace also advises on plans and
/// sells them here: after the user confirms, the order's QR appears in the
/// chat and the result is announced. Replies are read aloud only when asked:
/// "Nghe" on a message reads that one; the switch in the bar reads every new
/// reply (remembered). Opened from a plan reminder ([renewPlan]), it starts
/// with that plan's offer.
class AssistantScreen extends ConsumerStatefulWidget {
  const AssistantScreen({super.key, this.renewPlan});

  /// Code of a plan to offer for renewal right away.
  final String? renewPlan;

  @override
  ConsumerState<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends ConsumerState<AssistantScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final _recorder = VoiceRecorder();
  final _tts = FlutterTts();
  final _stopwatch = Stopwatch();

  /// Ticks on every word read aloud: Ace pulses with it.
  final ValueNotifier<int> _words = ValueNotifier<int>(0);

  /// Messages already shown (a new one slides in once) and already reacted to.
  final Set<ChatEntry> _appeared = Set<ChatEntry>.identity();
  final Set<ChatEntry> _noticed = Set<ChatEntry>.identity();
  late final AssistantChat _chat;
  StreamSubscription<ChatEntry>? _speech;
  Timer? _ticker;
  Timer? _moodTimer;
  bool _recording = false;

  /// A short smile or droop after a result.
  AceMood? _flash;

  /// Read every new reply aloud (LocalPreferences; off by default).
  bool _autoSpeak = false;

  /// The message being read, and the one asked for last.
  ChatEntry? _speaking;
  ChatEntry? _queued;

  @override
  void initState() {
    super.initState();
    unawaited(_tts.setLanguage('vi-VN'));
    unawaited(_tts.setSpeechRate(0.5));
    _tts
      ..setStartHandler(_onSpeechStart)
      ..setCompletionHandler(_onSpeechEnd)
      ..setCancelHandler(_onSpeechEnd)
      ..setErrorHandler((_) => _onSpeechEnd())
      ..setProgressHandler((text, start, end, word) {
        if (mounted) _words.value++;
      });
    unawaited(_loadAutoSpeak());
    _chat = ref.read(assistantChatProvider);
    _appeared.addAll(_chat.entries);
    _noticed.addAll(_chat.entries);
    _speech = _chat.speech.listen((entry) {
      if (_autoSpeak) _read(entry);
    });
    _chat
      ..addListener(_onChat)
      ..resume();
    if (_chat.entries.isNotEmpty) _toBottom(animate: false);
    if (widget.renewPlan != null) unawaited(_offerRenewal(widget.renewPlan!));
  }

  /// The renewal offer of a plan reminder (once per open offer).
  Future<void> _offerRenewal(String code) async {
    try {
      final options = await ref.read(paymentsApiProvider).options();
      final plan = options.plans.where((item) => item.code == code).firstOrNull;
      final alreadyOffered = _chat.entries
          .any((entry) => entry.offer?.planCode == code && entry.offerState == OfferState.open);
      if (!mounted || plan == null || !options.available || alreadyOffered) return;
      _chat.offerPlan(plan);
    } catch (_) {
      // Payments unavailable: the chat opens normally.
    }
  }

  @override
  void dispose() {
    _chat.removeListener(_onChat);
    unawaited(_speech?.cancel());
    _chat.pause();
    _ticker?.cancel();
    _moodTimer?.cancel();
    unawaited(_tts.stop());
    unawaited(_recorder.dispose());
    _words.dispose();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onChat() {
    final fresh = [for (final entry in _chat.entries) if (!_noticed.contains(entry)) entry];
    _noticed
      ..clear()
      ..addAll(_chat.entries);
    if (fresh.isEmpty) return;
    _toBottom();
    _react(fresh);
  }

  /// Ace smiles when the commands of a reply went out and droops when
  /// something failed.
  void _react(List<ChatEntry> fresh) {
    if (fresh.any((entry) => entry.role == ChatRole.error)) {
      _flashMood(AceMood.sorry);
      return;
    }
    final actions = [for (final entry in fresh) ...entry.actions];
    if (actions.isEmpty) return;
    if (actions.any((action) => action.status == 'failed' || action.status == 'refused')) {
      _flashMood(AceMood.sorry);
    } else if (actions.every((action) => action.status == 'sent' || action.status == 'done')) {
      _flashMood(AceMood.happy);
    }
  }

  /// A smile when a confirmed command went out, a droop when it did not.
  void _feel(AssistantAction? result) {
    if (!mounted || result == null) return;
    if (result.status == 'sent' || result.status == 'done') {
      _flashMood(AceMood.happy);
    } else if (result.status == 'failed' || result.status == 'refused') {
      _flashMood(AceMood.sorry);
    }
  }

  void _flashMood(AceMood mood) {
    _moodTimer?.cancel();
    setState(() => _flash = mood);
    _moodTimer = Timer(const Duration(milliseconds: 1800), () {
      if (mounted) setState(() => _flash = null);
    });
  }

  AceMood _moodNow(bool busy) {
    if (_recording) return AceMood.listening;
    if (busy) return AceMood.thinking;
    final flash = _flash;
    if (flash != null) return flash;
    if (_speaking != null) return AceMood.speaking;
    return AceMood.idle;
  }

  void _toBottom({bool animate = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      final end = _scroll.position.maxScrollExtent;
      if (animate) {
        _scroll.animateTo(end, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      } else {
        _scroll.jumpTo(end);
      }
    });
  }

  Future<void> _loadAutoSpeak() async {
    final on = await ref.read(localPreferencesProvider).readAssistantAutoSpeak();
    if (mounted) setState(() => _autoSpeak = on);
  }

  void _onSpeechStart() {
    if (mounted && _queued != null && !identical(_speaking, _queued)) setState(() => _speaking = _queued);
  }

  void _onSpeechEnd() {
    if (mounted && _speaking != null) setState(() => _speaking = null);
  }

  /// Reads [entry] aloud instead of whatever is being read ("Ace" as "ây s").
  void _read(ChatEntry entry) {
    if (entry.text.isEmpty) return;
    _queued = entry;
    setState(() => _speaking = entry);
    unawaited(_tts.stop().then((_) => _tts.speak(speakable(entry.text))));
  }

  void _stopReading() {
    _queued = null;
    unawaited(_tts.stop());
    if (_speaking != null) setState(() => _speaking = null);
  }

  void _toggleRead(ChatEntry entry) {
    if (identical(_speaking, entry)) {
      _stopReading();
    } else {
      _read(entry);
    }
  }

  Future<void> _toggleAutoSpeak() async {
    final on = !_autoSpeak;
    setState(() => _autoSpeak = on);
    if (!on) _stopReading();
    _snack(on ? 'Ace sẽ tự đọc các câu trả lời mới.' : 'Đã tắt tự đọc. Bấm "Nghe" ở từng câu để nghe.');
    try {
      await ref.read(localPreferencesProvider).writeAssistantAutoSpeak(on);
    } catch (_) {
      // Not remembered this time; the switch still works until the chat closes.
    }
  }

  Future<void> _sendText([String? preset]) async {
    final text = (preset ?? _input.text).trim();
    if (text.isEmpty || _chat.busy) return;
    _input.clear();
    _stopReading();
    await _chat.sendText(text);
  }

  Future<void> _toggleRecording() async {
    if (_recording) {
      await _finishRecording();
      return;
    }
    if (_chat.busy) return;
    if (!await _recorder.hasPermission()) {
      _snack('Ứng dụng cần quyền dùng micro. Hãy cho phép trong phần Cài đặt của máy.');
      return;
    }
    if (!mounted) return;
    FocusScope.of(context).unfocus();
    _stopReading();
    try {
      await _recorder.start();
    } catch (_) {
      _snack('Không mở được micro, hãy thử lại.');
      return;
    }
    unawaited(HapticFeedback.lightImpact());
    _stopwatch
      ..reset()
      ..start();
    setState(() => _recording = true);
    _ticker = Timer.periodic(const Duration(milliseconds: 200), (_) {
      if (!mounted) return;
      setState(() {});
      if (_stopwatch.elapsed >= _maxRecording) unawaited(_finishRecording());
    });
  }

  Future<void> _finishRecording() async {
    if (!_recording) return;
    _ticker?.cancel();
    _stopwatch.stop();
    setState(() => _recording = false);
    unawaited(HapticFeedback.selectionClick());
    final pcm = await _recorder.stop();
    final check = checkSpeech(pcm, VoiceRule.verify);
    if (!check.ok) {
      _snack(check.problem!);
      return;
    }
    await _chat.sendVoice(wavBytes(pcm));
  }

  /// "Hủy": what was recorded is thrown away.
  Future<void> _cancelRecording() async {
    if (!_recording) return;
    _ticker?.cancel();
    _stopwatch.stop();
    setState(() => _recording = false);
    await _recorder.cancel();
  }

  Future<void> _confirm(ChatEntry entry, AssistantAction action) async {
    if (action.needsPin) {
      await _confirmWithPin(entry, action);
      return;
    }
    String? token;
    if (action.needsPassword) {
      final password = await requestAccountPassword(
        context,
        message: '"${action.kind == 'scene' ? action.target : action.label}" cần xác minh. Nhập mật khẩu tài khoản để tiếp tục.',
      );
      if (password == null) return;
      try {
        token = await ref.read(authRepositoryProvider).reauthenticate(password);
      } catch (error) {
        _snack(AppErrorMapper.mapError(error));
        return;
      }
    }
    _feel(await _chat.confirmAction(entry, action, reauthToken: token));
  }

  /// Opening a door: the PIN goes to the door, which checks it. A wrong PIN
  /// with tries left asks again, saying how many are left.
  Future<void> _confirmWithPin(ChatEntry entry, AssistantAction action) async {
    var current = action;
    String? notice;
    for (;;) {
      if (!mounted) return;
      final pin = await requestDevicePin(context, length: current.pinLength ?? 6, notice: notice);
      if (pin == null) return;
      final next = await _chat.confirmAction(entry, current, devicePin: pin);
      // Done, failed, or waiting for something other than the PIN: the chat says so.
      if (next == null || !next.pending || !next.needsPin) {
        _feel(next);
        return;
      }
      notice = next.reason == null ? null : 'Chưa mở được: ${next.reason}.';
      current = next;
    }
  }

  Future<void> _saveDraft(ChatEntry entry) async {
    await _chat.saveDraft(entry);
    if (mounted && entry.draftState == DraftState.saved) _flashMood(AceMood.happy);
  }

  Future<void> _reset() async {
    _stopReading();
    await _chat.reset();
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Widget? _footer(ChatEntry entry) {
    final main = _mainFooter(entry);
    if (entry.charts.isEmpty) return main;
    final ink = AceStyle.ink(context);
    final charts = Wrap(
      spacing: AppSpacing.xs,
      runSpacing: AppSpacing.xs,
      children: [
        for (final chart in entry.charts)
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              shape: const StadiumBorder(),
              foregroundColor: ink,
              side: BorderSide(color: ink.withValues(alpha: 0.4), width: 1.5),
            ),
            icon: const Icon(Icons.insights_rounded, size: 18),
            label: Text(entry.charts.length == 1 ? 'Xem biểu đồ' : 'Biểu đồ · ${chart.device}'),
            onPressed: () => context.push(AppRoutes.deviceStatsOf(chart.mac, range: chart.range)),
          ),
      ],
    );
    if (main == null) return charts;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [main, const SizedBox(height: AppSpacing.sm), charts],
    );
  }

  Widget? _mainFooter(ChatEntry entry) {
    if (entry.offer != null) {
      return OfferActions(
        offer: entry.offer!,
        state: entry.offerState,
        onBuy: (months) {
          _stopReading();
          unawaited(_chat.buy(entry, months));
        },
        onDismiss: () => _chat.dismissOffer(entry),
      );
    }
    if (entry.draft != null) {
      final sceneId = entry.savedSceneId;
      final automationId = entry.savedAutomationId;
      return DraftCard(
        draft: entry.draft!,
        state: entry.draftState,
        onSave: () {
          _stopReading();
          unawaited(_saveDraft(entry));
        },
        onDismiss: () => _chat.dismissDraft(entry),
        onOpen: automationId != null
            ? () => context.push(AppRoutes.automationEditOf(automationId))
            : sceneId != null
                ? () => context.push(AppRoutes.sceneEditOf(sceneId))
                : null,
      );
    }
    if (entry.quota) return QuotaPlans(onPick: _chat.offerPlan);
    return null;
  }

  Widget _entry(
    ChatEntry entry,
    bool busy,
    List<DeviceModel> devices, {
    required bool firstOfTurn,
    required bool latestTurn,
  }) {
    if (entry.role == ChatRole.assistant && entry.working) return const AceThinking();
    final fromUser = entry.role == ChatRole.user;
    final error = entry.role == ChatRole.error;
    final bubble = ChatBubble(
      fromUser: fromUser,
      text: entry.text,
      actions: entry.actions,
      options: entry.options,
      error: error,
      spoken: entry.spoken,
      working: entry.working,
      onConfirm: (action) => _confirm(entry, action),
      onOption: busy ? null : _sendText,
      footer: _footer(entry),
      speaking: identical(_speaking, entry),
      onSpeak: entry.role == ChatRole.assistant ? () => _toggleRead(entry) : null,
      avatar: fromUser || !firstOfTurn
          ? null
          : AceOrb(size: 28, animate: latestTurn, mood: error ? AceMood.sorry : AceMood.idle),
      lookOf: (action) => actionLook(action.kind, action.target, devices),
    );
    final order = entry.orderCode == null ? null : _chat.order(entry.orderCode!);
    if (order == null) return bubble;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        bubble,
        ChatOrderCard(
          order: order,
          replaced: _chat.isReplaced(order.code),
          busy: busy,
          onReport: () => _chat.report(order.code),
          onCancel: () => _chat.cancelOrder(order.code),
          onRenew: () => _chat.renew(order.code),
        ),
      ],
    );
  }

  /// Index of the first message of Ace's latest turn, or -1 when the user spoke last.
  static int _lastTurnStart(List<ChatEntry> entries) {
    var index = entries.length - 1;
    if (index < 0 || entries[index].role == ChatRole.user) return -1;
    while (index > 0 && entries[index - 1].role != ChatRole.user) {
      index--;
    }
    return index;
  }

  Widget _conversation(List<ChatEntry> entries, bool busy, List<DeviceModel> devices) {
    final latest = _lastTurnStart(entries);
    return ListView.builder(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.smMd, AppSpacing.md, AppSpacing.sm),
      itemCount: entries.length,
      itemBuilder: (context, index) {
        final entry = entries[index];
        final firstOfTurn = entry.role != ChatRole.user && (index == 0 || entries[index - 1].role == ChatRole.user);
        return _Appear(
          key: ObjectKey(entry),
          animate: _appeared.add(entry),
          child: _entry(entry, busy, devices, firstOfTurn: firstOfTurn, latestTurn: index == latest),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final chat = ref.watch(assistantChatProvider);
    final entries = chat.entries;
    final busy = chat.busy;
    final usage = ref.watch(assistantUsageProvider).valueOrNull;
    final devices = ref.watch(devicesProvider).valueOrNull ?? const <DeviceModel>[];
    final mood = _moodNow(busy);
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: _AceTitle(mood: mood, levels: _recording ? _recorder.levels : null, words: _words),
        actions: [
          IconButton(
            tooltip: _autoSpeak ? 'Tắt tự đọc câu trả lời' : 'Bật tự đọc câu trả lời',
            icon: Icon(_autoSpeak ? LucideIcons.volume2 : LucideIcons.volumeX),
            onPressed: _toggleAutoSpeak,
          ),
          IconButton(
            tooltip: 'Cuộc trò chuyện mới',
            icon: const Icon(LucideIcons.rotateCcw),
            onPressed: entries.isEmpty || busy ? null : _reset,
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (usage != null)
              _UsageLine(
                fraction: usage.usedFraction,
                label: _planLabel(usage.plan.name, usage.expiresAt),
                warn: _endsSoon(usage.expiresAt),
                onTap: () => context.push(AppRoutes.profilePlans),
              ),
            Expanded(
              child: entries.isEmpty
                  ? _WelcomeLoader(listening: _recording, onPick: _sendText)
                  : _conversation(entries, busy, devices),
            ),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 250),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: SizeTransition(sizeFactor: animation, axisAlignment: -1, child: child),
              ),
              child: _recording
                  ? AceListeningPanel(
                      key: const ValueKey('listening'),
                      elapsed: _stopwatch.elapsed,
                      limit: _maxRecording,
                      levels: _recorder.levels,
                      onCancel: _cancelRecording,
                      onSend: _finishRecording,
                    )
                  : AceInputBar(
                      key: const ValueKey('input'),
                      controller: _input,
                      busy: busy,
                      onSend: _sendText,
                      onMic: _toggleRecording,
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A paid plan ending within three days (the reminders' window).
bool _endsSoon(DateTime? expiresAt) =>
    expiresAt != null && expiresAt.difference(DateTime.now()) < const Duration(days: 3);

String _planLabel(String name, DateTime? expiresAt) =>
    _endsSoon(expiresAt) ? 'Gói $name · hết hạn ${TimeFormat.date(expiresAt!)}' : 'Gói $name';

/// Ace and what it is doing, in the bar.
class _AceTitle extends StatelessWidget {
  const _AceTitle({required this.mood, required this.levels, required this.words});

  final AceMood mood;

  /// Microphone loudness while listening.
  final Stream<double>? levels;

  /// Ticks on every word read aloud.
  final Listenable words;

  static (String, Color) _status(AceMood mood) => switch (mood) {
        AceMood.listening => ('Đang nghe…', const Color(0xFF00A396)),
        AceMood.thinking => ('Đang suy nghĩ…', const Color(0xFFF5A623)),
        AceMood.speaking => ('Đang nói…', const Color(0xFF00A396)),
        AceMood.happy => ('Xong rồi', const Color(0xFF2BB673)),
        AceMood.sorry => ('Chưa làm được', const Color(0xFFE5484D)),
        AceMood.idle => ('Sẵn sàng', const Color(0xFF2BB673)),
      };

  @override
  Widget build(BuildContext context) {
    final (status, dot) = _status(mood);
    return Row(
      children: [
        AceOrb(size: 34, mood: mood, level: levels, beat: words),
        const SizedBox(width: AppSpacing.smMd),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Ace',
                style: context.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700, height: 1.15),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 300),
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Semantics(
                      liveRegion: true,
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 250),
                        child: Text(
                          'Trợ lý nhà · $status',
                          key: ValueKey(status),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.textTheme.bodySmall?.copyWith(color: context.colorScheme.onSurfaceVariant),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// How much of the month's allowance is used; opens Gói dịch vụ.
class _UsageLine extends StatelessWidget {
  const _UsageLine({required this.fraction, required this.label, required this.warn, required this.onTap});

  final double fraction;
  final String label;

  /// The plan ends within three days.
  final bool warn;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final muted = context.colorScheme.onSurfaceVariant;
    final percent = (fraction * 100).clamp(0, 100).round();
    return Semantics(
      button: true,
      label: '$label, đã dùng $percent% tháng này',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(AppSpacing.mdLg, 2, AppSpacing.mdLg, AppSpacing.sm),
          child: Row(
            children: [
              Icon(LucideIcons.zap, size: 14, color: muted),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: LinearProgressIndicator(
                  value: fraction.clamp(0.0, 1.0),
                  minHeight: 5,
                  borderRadius: BorderRadius.circular(3),
                  color: AceStyle.ink(context),
                  backgroundColor: context.colorScheme.onSurface.withValues(alpha: 0.1),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Text(
                label,
                style: context.textTheme.bodySmall?.copyWith(color: warn ? context.neu.warningColor : muted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The empty chat with what the welcome needs: the user's name, the devices
/// and whether the home has a location for the weather.
class _WelcomeLoader extends ConsumerWidget {
  const _WelcomeLoader({required this.listening, required this.onPick});

  final bool listening;
  final void Function(String text) onPick;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final devices = ref.watch(devicesProvider).valueOrNull;
    final home = ref.watch(homeWeatherProvider).valueOrNull;
    final name = ref.watch(accountOverviewProvider).valueOrNull?.user.fullName;
    final now = DateTime.now();
    return AceWelcome(
      greeting: aceGreeting(now, name),
      home: devices == null || devices.isEmpty ? null : HomeSummary.of(devices),
      suggestions: aceSuggestions(
        devices: devices ?? const [],
        weather: home != null && home.enabled && home.location != null,
        now: now,
      ),
      listening: listening,
      onPick: onPick,
    );
  }
}

/// A new message fades and rises into place, once.
class _Appear extends StatefulWidget {
  const _Appear({super.key, required this.animate, required this.child});

  final bool animate;
  final Widget child;

  @override
  State<_Appear> createState() => _AppearState();
}

class _AppearState extends State<_Appear> with SingleTickerProviderStateMixin {
  late final AnimationController _motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 380),
    value: widget.animate ? 0 : 1,
  );
  late final CurvedAnimation _curve = CurvedAnimation(parent: _motion, curve: Curves.easeOutCubic);

  @override
  void initState() {
    super.initState();
    if (widget.animate) unawaited(_motion.forward());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) _motion.value = 1;
  }

  @override
  void dispose() {
    _curve.dispose();
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _curve,
      child: widget.child,
      builder: (context, child) => Opacity(
        opacity: _curve.value,
        child: Transform.translate(offset: Offset(0, 12 * (1 - _curve.value)), child: child),
      ),
    );
  }
}
