import 'package:memoir/domain/models/journal_entry.dart';

/// Preserved synchronization conflict containing both local and remote entry snapshots.
class SyncConflict {
  const SyncConflict({
    required this.id,
    required this.entryId,
    required this.localEntry,
    required this.remoteEntry,
    required this.detectedAtUtc,
    this.resolved = false,
  });

  final String id;
  final String entryId;
  final JournalEntry localEntry;
  final JournalEntry remoteEntry;
  final DateTime detectedAtUtc;
  final bool resolved;
}
