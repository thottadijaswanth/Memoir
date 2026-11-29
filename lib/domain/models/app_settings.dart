/// User preferences persisted inside the encrypted local database.
class AppSettings {
  const AppSettings({
    this.journalFontSize = 17.0,
    this.useSerifBody = true,
    this.showOnThisDay = true,
    this.showMoodSelector = true,
    this.connectedGoogleEmail,
    this.lastSyncedAtUtc,
    this.lastSyncError,
  });

  final double journalFontSize;
  final bool useSerifBody;
  final bool showOnThisDay;
  final bool showMoodSelector;
  final String? connectedGoogleEmail;
  final DateTime? lastSyncedAtUtc;
  final String? lastSyncError;

  AppSettings copyWith({
    double? journalFontSize,
    bool? useSerifBody,
    bool? showOnThisDay,
    bool? showMoodSelector,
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
