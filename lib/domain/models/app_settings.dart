/// User preferences persisted inside the encrypted local database.
class AppSettings {
  const AppSettings({
    this.journalFontSize = 17.0,
    this.useSerifBody = true,
    this.showOnThisDay = true,
    this.showMoodSelector = true,
    this.occasionRemindersEnabled = true,
    this.goalRemindersEnabled = true,
    this.connectedGoogleEmail,
    this.lastSyncedAtUtc,
    this.lastSyncError,
  });

  final double journalFontSize;
  final bool useSerifBody;
  final bool showOnThisDay;
  final bool showMoodSelector;
  final bool occasionRemindersEnabled;
  final bool goalRemindersEnabled;
  final String? connectedGoogleEmail;
  final DateTime? lastSyncedAtUtc;
  final String? lastSyncError;

  AppSettings copyWith({
    double? journalFontSize,
    bool? useSerifBody,
    bool? showOnThisDay,
    bool? showMoodSelector,
    bool? occasionRemindersEnabled,
    bool? goalRemindersEnabled,
    String? connectedGoogleEmail,
    bool clearConnectedGoogleEmail = false,
    DateTime? lastSyncedAtUtc,
    String? lastSyncError,
    bool clearLastSyncError = false,
  }) {
    return AppSettings(
      journalFontSize: journalFontSize ?? this.journalFontSize,
      useSerifBody: useSerifBody ?? this.useSerifBody,
      showOnThisDay: showOnThisDay ?? this.showOnThisDay,
      showMoodSelector: showMoodSelector ?? this.showMoodSelector,
      occasionRemindersEnabled:
          occasionRemindersEnabled ?? this.occasionRemindersEnabled,
      goalRemindersEnabled:
          goalRemindersEnabled ?? this.goalRemindersEnabled,
      connectedGoogleEmail: clearConnectedGoogleEmail
          ? null
          : (connectedGoogleEmail ?? this.connectedGoogleEmail),
      lastSyncedAtUtc: lastSyncedAtUtc ?? this.lastSyncedAtUtc,
      lastSyncError: clearLastSyncError
          ? null
          : (lastSyncError ?? this.lastSyncError),
    );
  }
}
