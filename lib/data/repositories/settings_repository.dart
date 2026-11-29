import 'package:drift/drift.dart';
import 'package:memoir/data/database/memoir_database.dart';
import 'package:memoir/domain/models/app_settings.dart';

/// Persists encrypted user preferences in the SQLCipher/SQLite3MultipleCiphers database.
class SettingsRepository {
  SettingsRepository(this._db);

  final MemoirDatabase _db;

  static const _fontSizeKey = 'journal_font_size';
  static const _serifBodyKey = 'use_serif_body';
  static const _onThisDayKey = 'show_on_this_day';
  static const _moodSelectorKey = 'show_mood_selector';
  static const _occasionRemindersKey = 'occasion_reminders_enabled';
  static const _goalRemindersKey = 'goal_reminders_enabled';
  static const _googleEmailKey = 'connected_google_email';
  static const _lastSyncKey = 'last_synced_at_utc';
  static const _lastSyncErrKey = 'last_sync_error';

  Future<AppSettings> load() async {
    final rows = await _db.select(_db.preferences).get();
    final map = <String, String>{for (final r in rows) r.key: r.value};
    return AppSettings(
      journalFontSize: double.tryParse(map[_fontSizeKey] ?? '') ?? 17.0,
      useSerifBody: map[_serifBodyKey] != 'false',
      showOnThisDay: map[_onThisDayKey] != 'false',
      showMoodSelector: map[_moodSelectorKey] != 'false',
      occasionRemindersEnabled: map[_occasionRemindersKey] != 'false',
      goalRemindersEnabled: map[_goalRemindersKey] != 'false',
      connectedGoogleEmail: map[_googleEmailKey],
      lastSyncedAtUtc: map[_lastSyncKey] != null
          ? DateTime.tryParse(map[_lastSyncKey]!)?.toUtc()
          : null,
      lastSyncError: map[_lastSyncErrKey],
    );
  }

  Future<void> save(AppSettings settings) async {
    await _db.transaction(() async {
      await _put(_fontSizeKey, settings.journalFontSize.toString());
      await _put(_serifBodyKey, settings.useSerifBody.toString());
      await _put(_onThisDayKey, settings.showOnThisDay.toString());
      await _put(_moodSelectorKey, settings.showMoodSelector.toString());
      await _put(
        _occasionRemindersKey,
        settings.occasionRemindersEnabled.toString(),
      );
      await _put(
        _goalRemindersKey,
        settings.goalRemindersEnabled.toString(),
      );
      await _putOrDelete(_googleEmailKey, settings.connectedGoogleEmail);
      await _putOrDelete(
        _lastSyncKey,
        settings.lastSyncedAtUtc?.toUtc().toIso8601String(),
      );
      await _putOrDelete(_lastSyncErrKey, settings.lastSyncError);
    });
  }

  Future<void> _put(String key, String value) async {
    await _db.into(_db.preferences).insertOnConflictUpdate(
      PreferencesCompanion(key: Value(key), value: Value(value)),
    );
  }

  Future<void> _putOrDelete(String key, String? value) async {
    if (value == null) {
      await (_db.delete(_db.preferences)..where((t) => t.key.equals(key))).go();
    } else {
      await _put(key, value);
    }
  }
}
