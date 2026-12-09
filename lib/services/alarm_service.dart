import 'dart:async';
import 'package:alarm/alarm.dart' as plugin;
import 'package:flutter/foundation.dart';
import '../models/alarm.dart';
import 'notifier.dart';
import 'storage_service.dart';

/// Keeps the list of alarms and hands them to Android's alarm system,
/// so they still ring when the app is closed or the phone is locked.
///
/// Every alarm of ours uses 8 "slots" in the system scheduler:
///   slots 0-6 = one per weekday (the next time that weekday comes around)
///   slot 7    = the snooze
/// The app re-arms the coming days every time it opens.
class AlarmService extends ChangeNotifier {
  AlarmService._();
  static final AlarmService instance = AlarmService._();

  static const int _slotsPerAlarm = 8;
  static const int _snoozeSlot = 7;
  static const int _testId = 2000000000;
  static const String _testPayload = 'test';
  static const String _soundAsset = 'assets/alarm.wav';
  static const int _snoozeMinutes = 5;

  final List<Alarm> alarms = [];

  /// The alarm that is ringing right now (null when quiet).
  Alarm? ringingAlarm;

  int? _ringingId;
  StreamSubscription<dynamic>? _ringSub;

  Future<void> init() async {
    await plugin.Alarm.init();
    await Notifier.refresh();

    await _ringSub?.cancel();
    _ringSub = plugin.Alarm.ringing.listen(_onRingingChanged);

    final saved = await StorageService.loadAlarms();
    alarms
      ..clear()
      ..addAll(saved);
    for (final alarm in alarms) {
      await _register(alarm);
    }
    _sortAlarms();
    notifyListeners();
  }

  // ---------- talking to the Android alarm plugin ----------

  /// The plugin needs a number as id, so turn our text id into a stable one.
  int _baseId(Alarm alarm) {
    var hash = 5381;
    for (final unit in alarm.id.codeUnits) {
      hash = ((hash * 33) + unit) & 0xFFFFFF;
    }
    return hash * _slotsPerAlarm;
  }

  int _slotId(Alarm alarm, int slot) => _baseId(alarm) + slot;

  plugin.AlarmSettings _settings({
    required int id,
    required DateTime when,
    required String title,
    required String body,
    required String payload,
    bool canSnooze = true,
  }) {
    return plugin.AlarmSettings(
      id: id,
      dateTime: when,
      assetAudioPath: _soundAsset,
      loopAudio: true,
      vibrate: true,
      warningNotificationOnKill: false,
      androidFullScreenIntent: true,
      // Keep ringing even if the app is swiped away from recent apps.
      androidStopAlarmOnTermination: false,
      androidSnoozeDuration:
          canSnooze ? const Duration(minutes: _snoozeMinutes) : null,
      payload: payload,
      volumeSettings: plugin.VolumeSettings.fade(
        volume: 0.8,
        fadeDuration: const Duration(seconds: 5),
        volumeEnforced: false,
      ),
      notificationSettings: plugin.NotificationSettings(
        title: title,
        body: body,
        stopButton: 'Stop',
        androidSnoozeButton: canSnooze ? 'Snooze' : null,
      ),
    );
  }

  Future<void> _set(Alarm alarm, int id, DateTime when) async {
    try {
      await plugin.Alarm.set(
        alarmSettings: _settings(
          id: id,
          when: when,
          title: 'Alarm ${alarm.timeText}',
          body: alarm.label.isEmpty ? 'Alarm' : alarm.label,
          payload: alarm.id,
        ),
      );
    } catch (e) {
      debugPrint('Could not schedule the alarm: $e');
    }
  }

  /// Works out the next ring time and gives Android the coming days.
  /// [days] is 6 on purpose when the app opens: the 7th day would reuse the
  /// slot of an alarm that may be ringing at this very moment.
  Future<void> _register(Alarm alarm, {int days = 6}) async {
    final now = DateTime.now();
    var first = DateTime(now.year, now.month, now.day, alarm.hour, alarm.minute);
    if (!first.isAfter(now)) {
      first = DateTime(now.year, now.month, now.day + 1, alarm.hour, alarm.minute);
    }
    alarm.nextRing = first;
    if (!alarm.isOn) return;

    for (var i = 0; i < days; i++) {
      final when = DateTime(
        first.year,
        first.month,
        first.day + i,
        alarm.hour,
        alarm.minute,
      );
      await _set(alarm, _slotId(alarm, when.weekday % 7), when);
    }
  }

  /// Removes every scheduled ring of this alarm from Android.
  Future<void> _cancel(Alarm alarm) async {
    for (var slot = 0; slot < _slotsPerAlarm; slot++) {
      try {
        await plugin.Alarm.stop(_slotId(alarm, slot));
      } catch (e) {
        debugPrint('Could not cancel the alarm: $e');
      }
    }
  }

  void _onRingingChanged(plugin.AlarmSet alarmSet) {
    if (alarmSet.alarms.isEmpty) {
      if (ringingAlarm != null) {
        ringingAlarm = null;
        _ringingId = null;
        notifyListeners();
      }
      return;
    }
    final settings = alarmSet.alarms.first;
    if (_ringingId == settings.id && ringingAlarm != null) return;
    _ringingId = settings.id;
    ringingAlarm = _alarmFor(settings.payload);
    notifyListeners();
  }

  Alarm _alarmFor(String? payload) {
    for (final alarm in alarms) {
      if (alarm.id == payload) return alarm;
    }
    final now = DateTime.now();
    return Alarm(
      id: 'test',
      hour: now.hour,
      minute: now.minute,
      label: 'Test alarm',
    );
  }

  // ---------- what the screens use ----------

  void _sortAlarms() {
    alarms.sort(
      (a, b) => (a.hour * 60 + a.minute).compareTo(b.hour * 60 + b.minute),
    );
  }

  /// The active alarm that will ring soonest (null if none).
  Alarm? get nextAlarm {
    Alarm? best;
    for (final alarm in alarms) {
      final next = alarm.nextRing;
      if (!alarm.isOn || next == null) continue;
      final bestNext = best?.nextRing;
      if (bestNext == null || next.isBefore(bestNext)) {
        best = alarm;
      }
    }
    return best;
  }

  Future<void> stopRinging() async {
    final id = _ringingId;
    final alarm = ringingAlarm;
    ringingAlarm = null;
    _ringingId = null;
    notifyListeners();
    if (id == null) return;

    try {
      await plugin.Alarm.stop(id);
    } catch (e) {
      debugPrint('Could not stop the alarm sound: $e');
    }
    // Arm this weekday again for next week.
    if (alarm != null && alarm.id != _testPayload) {
      await _register(alarm, days: 7);
      notifyListeners();
    }
  }

  /// Stops the sound and makes the alarm ring again after a few minutes.
  Future<void> snooze(Alarm alarm, {int minutes = _snoozeMinutes}) async {
    final id = _ringingId;
    ringingAlarm = null;
    _ringingId = null;
    notifyListeners();

    if (id != null) {
      try {
        await plugin.Alarm.stop(id);
      } catch (e) {
        debugPrint('Could not stop the alarm sound: $e');
      }
    }
    if (alarm.id == _testPayload) return;

    await _register(alarm, days: 7);
    final when = DateTime.now().add(Duration(minutes: minutes));
    alarm.nextRing = when;
    await _set(alarm, _slotId(alarm, _snoozeSlot), when);
    notifyListeners();
  }

  /// Rings in a couple of seconds so you can check sound and notification.
  Future<void> testRing() async {
    if (ringingAlarm != null) return;
    try {
      await plugin.Alarm.set(
        alarmSettings: _settings(
          id: _testId,
          when: DateTime.now().add(const Duration(seconds: 2)),
          title: 'Test alarm',
          body: 'Alarm sound check',
          payload: _testPayload,
          canSnooze: false,
        ),
      );
    } catch (e) {
      debugPrint('Could not start the test alarm: $e');
    }
  }

  Future<void> addAlarm(Alarm alarm) async {
    await _register(alarm);
    alarms.add(alarm);
    _sortAlarms();
    notifyListeners();
    await StorageService.saveAlarms(alarms);
  }

  Future<void> updateAlarm(Alarm updated) async {
    final index = alarms.indexWhere((a) => a.id == updated.id);
    if (index == -1) return;
    await _cancel(updated);
    await _register(updated);
    alarms[index] = updated;
    _sortAlarms();
    notifyListeners();
    await StorageService.saveAlarms(alarms);
  }

  Future<void> setAlarmOn(Alarm alarm, bool value) async {
    alarm.isOn = value;
    notifyListeners();
    if (value) {
      await _register(alarm);
    } else {
      await _cancel(alarm);
    }
    notifyListeners();
    await StorageService.saveAlarms(alarms);
  }

  Future<void> deleteAlarm(Alarm alarm) async {
    alarms.removeWhere((a) => a.id == alarm.id);
    notifyListeners();
    await _cancel(alarm);
    await StorageService.saveAlarms(alarms);
  }
}
