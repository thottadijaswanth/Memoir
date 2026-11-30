import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons_300.dart';
import 'package:memoir/app/di.dart';
import 'package:memoir/core/theme/memoir_colors.dart';
import 'package:memoir/core/theme/memoir_spacing.dart';
import 'package:memoir/core/theme/memoir_typography.dart';
import 'package:memoir/core/utils/date_formats.dart';
import 'package:memoir/core/widgets/memoir_divider.dart';
import 'package:memoir/core/widgets/memoir_status_pill.dart';
import 'package:memoir/domain/models/attachment.dart';
import 'package:memoir/domain/models/goal_item.dart';
import 'package:memoir/domain/models/journal_entry.dart';
import 'package:memoir/domain/models/occasion_item.dart';
import 'package:memoir/domain/models/reflection_template.dart';
import 'package:memoir/security/lock/vault_controller.dart';
import 'package:memoir/sync/drive/sync_engine.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:uuid/uuid.dart';

enum _SaveStatus { idle, saving, saved, error }

/// The hero writing space of MEMOIR: spacious centered column, optional serif title,
/// Quill rich-text editor, debounced autosave, focus mode, optional daily prompts,
/// tags, mood, and encrypted image attachments.
class WritingScreen extends ConsumerStatefulWidget {
  const WritingScreen({
    super.key,
    this.existingEntry,
    this.initialDateKey,
    this.applyDailyTemplate = false,
    this.initialTags,
    this.initialGoalIds,
    this.initialOccasionIds,
  });

  final JournalEntry? existingEntry;
  final String? initialDateKey;
  final bool applyDailyTemplate;
  final List<String>? initialTags;
  final List<String>? initialGoalIds;
  final List<String>? initialOccasionIds;

  @override
  ConsumerState<WritingScreen> createState() => _WritingScreenState();
}

class _WritingScreenState extends ConsumerState<WritingScreen> {
  late final String _entryId;
  late String _entryDate;
  late DateTime _createdAtUtc;
  late TextEditingController _titleController;
  late QuillController _quillController;
  final FocusNode _editorFocusNode = FocusNode();
  final ScrollController _editorScrollController = ScrollController();

  List<String> _tags = [];
  List<String> _linkedGoalIds = [];
  List<String> _linkedOccasionIds = [];
  JournalMood? _mood;
  String? _templateId;
  List<JournalAttachment> _attachments = [];
  final Map<String, Uint8List> _decryptedThumbnails = {};

  bool _focusMode = false;
  bool _showToolbar = true;
  bool _dirty = false;
  bool _isDisposing = false;
  _SaveStatus _saveStatus = _SaveStatus.idle;
  Timer? _autosaveTimer;
  JournalEntry? _persistedSnapshot;

  @override
  void initState() {
    super.initState();
    final existing = widget.existingEntry;
    if (existing != null) {
      _entryId = existing.id;
      _entryDate = existing.entryDate;
      _createdAtUtc = existing.createdAtUtc;
      _titleController = TextEditingController(text: existing.title ?? '');
      _tags = List<String>.from(existing.tags);
      _linkedGoalIds = List<String>.from(existing.linkedGoalIds);
      _linkedOccasionIds = List<String>.from(existing.linkedOccasionIds);
      _mood = existing.mood;
      _templateId = existing.templateId;
      _persistedSnapshot = existing;
      _quillController = _buildQuillController(existing.bodyDeltaJson);
      _loadAttachments();
    } else {
      _entryId = const Uuid().v4();
      _entryDate =
          widget.initialDateKey ?? MemoirDateFormats.toDayKey(DateTime.now());
      _createdAtUtc = DateTime.now().toUtc();
      _titleController = TextEditingController();
      _tags = List<String>.from(widget.initialTags ?? const []);
      _linkedGoalIds = List<String>.from(widget.initialGoalIds ?? const []);
      _linkedOccasionIds =
          List<String>.from(widget.initialOccasionIds ?? const []);
      if (widget.applyDailyTemplate) {
        _templateId = ReflectionTemplates.dailyTemplateId;
        final ops = ReflectionTemplates.buildDeltaForPrompts(
          ReflectionTemplates.dailyPrompts,
        );
        _quillController = _buildQuillController(jsonEncode(ops));
      } else {
        _quillController = QuillController.basic();
      }
    }

    _titleController.addListener(_onChanged);
    _quillController.document.changes.listen((_) => _onChanged());

    ref.read(vaultProvider.notifier).onBeforeLock = _flushSaveBeforeLock;
  }

  QuillController _buildQuillController(String deltaJson) {
    try {
      final decoded = jsonDecode(deltaJson) as List<dynamic>;
      return QuillController(
        document: Document.fromJson(decoded),
        selection: const TextSelection.collapsed(offset: 0),
      );
    } catch (_) {
      return QuillController.basic();
    }
  }

  Future<void> _loadAttachments() async {
    final attRepo = ref.read(attachmentRepositoryProvider);
    final session = ref.read(vaultProvider).session;
    if (attRepo == null || session == null) return;
    final list = await attRepo.getAttachmentsForEntry(_entryId);
    if (!mounted) return;
    setState(() => _attachments = list);
    for (final att in list) {
      final bytes = await attRepo.decryptAttachmentBytes(
        attachment: att,
        session: session,
      );
      if (bytes != null && mounted) {
        setState(() => _decryptedThumbnails[att.id] = bytes);
      }
    }
  }

  void _onChanged() {
    if (_isDisposing) return;
    _dirty = true;
    if (_saveStatus != _SaveStatus.saving) {
      setState(() => _saveStatus = _SaveStatus.saving);
    }
    _autosaveTimer?.cancel();
    _autosaveTimer = Timer(const Duration(milliseconds: 700), _saveNow);
  }

  Future<void> _flushSaveBeforeLock() async {
    _autosaveTimer?.cancel();
    if (_dirty) {
      await _saveNow(silent: true);
    }
  }

  Future<void> _saveNow({bool silent = false}) async {
    _autosaveTimer?.cancel();
    final repo = ref.read(journalRepositoryProvider);
    if (repo == null) return;

    final titleText = _titleController.text.trim();
    final deltaJson = jsonEncode(_quillController.document.toDelta().toJson());
    final plainText = _quillController.document.toPlainText().trimRight();

    // Avoid saving an untouched completely blank new draft.
    if (_persistedSnapshot == null &&
        titleText.isEmpty &&
        plainText.isEmpty &&
        _attachments.isEmpty) {
      _dirty = false;
      if (!silent && mounted) {
        setState(() => _saveStatus = _SaveStatus.idle);
      }
      return;
    }

    try {
      final base = _persistedSnapshot;
      final draft = JournalEntry(
        id: _entryId,
        entryDate: _entryDate,
        createdAtUtc: _createdAtUtc,
        updatedAtUtc: DateTime.now().toUtc(),
        title: titleText.isEmpty ? null : titleText,
        bodyDeltaJson: deltaJson,
        plainText: plainText,
        tags: _tags,
        mood: _mood,
        templateId: _templateId,
        revision: base?.revision ?? 1,
        baseCloudRevision: base?.baseCloudRevision,
        cloudFileId: base?.cloudFileId,
        syncState: base?.syncState ?? EntrySyncState.pending,
        attachmentIds: _attachments.map((a) => a.id).toList(),
        linkedGoalIds: _linkedGoalIds,
        linkedOccasionIds: _linkedOccasionIds,
      );

      final saved = await repo.saveLocalEntry(draft);
      _persistedSnapshot = saved;
      _dirty = false;
      ref.read(syncControllerProvider.notifier).scheduleDebouncedSync();
      if (!silent && mounted) {
        setState(() => _saveStatus = _SaveStatus.saved);
      }
    } catch (_) {
      if (!silent && mounted) {
        setState(() => _saveStatus = _SaveStatus.error);
      }
    }
  }

  Future<void> _pickDate() async {
    final current = MemoirDateFormats.fromDayKey(_entryDate);
    final picked = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(1970),
      lastDate: DateTime(2100),
    );
    if (picked != null && mounted) {
      setState(() => _entryDate = MemoirDateFormats.toDayKey(picked));
      _onChanged();
    }
  }

  Future<void> _pickAndEncryptImage() async {
    final attRepo = ref.read(attachmentRepositoryProvider);
    final session = ref.read(vaultProvider).session;
    if (attRepo == null || session == null) return;

    final picked = await FilePicker.pickFile(type: FileType.image);
    if (picked == null) return;
    final bytes = await picked.readAsBytes();

    try {
      final att = await attRepo.addImageAttachment(
        entryId: _entryId,
        rawImageBytes: bytes,
        originalFileName: picked.name,
        session: session,
      );
      final decrypted = await attRepo.decryptAttachmentBytes(
        attachment: att,
        session: session,
      );
      if (!mounted) return;
      setState(() {
        _attachments = [..._attachments, att];
        if (decrypted != null) {
          _decryptedThumbnails[att.id] = decrypted;
        }
      });
      await _saveNow();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not attach image.')),
        );
      }
    }
  }

  Future<void> _removeAttachment(JournalAttachment att) async {
    final attRepo = ref.read(attachmentRepositoryProvider);
    if (attRepo == null) return;
    await attRepo.softDeleteAttachment(att.id);
    if (!mounted) return;
    setState(() {
      _attachments = _attachments.where((a) => a.id != att.id).toList();
      _decryptedThumbnails.remove(att.id);
    });
    await _saveNow();
  }

  void _insertDailyReflectionTemplate() {
    final currentPlain = _quillController.document.toPlainText().trim();
    final ops = ReflectionTemplates.buildDeltaForPrompts(
      ReflectionTemplates.dailyPrompts,
    );
    if (currentPlain.isEmpty) {
      setState(() {
        _templateId = ReflectionTemplates.dailyTemplateId;
        _quillController.dispose();
        _quillController = _buildQuillController(jsonEncode(ops));
        _quillController.document.changes.listen((_) => _onChanged());
      });
    } else {
      final len = _quillController.document.length;
      _quillController.document.insert(len - 1, '\n');
      var offset = _quillController.document.length - 1;
      for (final prompt in ReflectionTemplates.dailyPrompts) {
        final line = '${prompt.heading}\n\n';
        _quillController.document.insert(offset, line);
        offset += line.length;
      }
      _templateId = ReflectionTemplates.dailyTemplateId;
    }
    _onChanged();
  }

  Future<void> _addTagDialog() async {
    final ctrl = TextEditingController();
    final tag = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add tag'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'e.g. Travel, Quiet, Ideas'),
          onSubmitted: (v) => Navigator.of(ctx).pop(v.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('Add'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (tag != null && tag.isNotEmpty && !_tags.contains(tag)) {
      setState(() => _tags = [..._tags, tag]);
      _onChanged();
    }
  }

  bool _hasCategory(String category) {
    final lower = category.toLowerCase();
    return _tags.any((t) => t.toLowerCase() == lower);
  }

  void _toggleCategory(String category) {
    final lower = category.toLowerCase();
    setState(() {
      if (_hasCategory(category)) {
        _tags = _tags.where((t) => t.toLowerCase() != lower).toList();
      } else {
        _tags = [..._tags, category];
      }
    });
    _onChanged();
  }

  Future<void> _pickLinkedGoals() async {
    final goals = ref.read(activeGoalsProvider).asData?.value ?? const <GoalItem>[];
    if (goals.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No goals yet. Create a goal from Entries or Home.'),
        ),
      );
      return;
    }
    final selected = Set<String>.from(_linkedGoalIds);
    final result = await showDialog<Set<String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: const Text('Link goals'),
          content: SizedBox(
            width: 380,
            child: ListView(
              shrinkWrap: true,
              children: goals.map((g) {
                final checked = selected.contains(g.id);
                return CheckboxListTile(
                  value: checked,
                  title: Text(g.title),
                  subtitle: Text('${g.status.label} · ${g.effectiveProgress}%'),
                  onChanged: (v) => setModalState(() {
                    if (v == true) {
                      selected.add(g.id);
                    } else {
                      selected.remove(g.id);
                    }
                  }),
                );
              }).toList(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(selected),
              child: const Text('Done'),
            ),
          ],
        ),
      ),
    );
    if (result != null && mounted) {
      setState(() => _linkedGoalIds = result.toList());
      _onChanged();
    }
  }

  Future<void> _pickLinkedOccasions() async {
    final occasions =
        ref.read(activeOccasionsProvider).asData?.value ?? const <OccasionItem>[];
    if (occasions.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No occasions yet. Create one from Entries or Calendar.'),
        ),
      );
      return;
    }
    final selected = Set<String>.from(_linkedOccasionIds);
    final result = await showDialog<Set<String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: const Text('Link occasions'),
          content: SizedBox(
            width: 380,
            child: ListView(
              shrinkWrap: true,
              children: occasions.map((o) {
                final checked = selected.contains(o.id);
                return CheckboxListTile(
                  value: checked,
                  title: Text(o.name),
                  subtitle: Text('${o.occasionType.label} · ${o.occasionDate}'),
                  onChanged: (v) => setModalState(() {
                    if (v == true) {
                      selected.add(o.id);
                    } else {
                      selected.remove(o.id);
                    }
                  }),
                );
              }).toList(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(selected),
              child: const Text('Done'),
            ),
          ],
        ),
      ),
    );
    if (result != null && mounted) {
      setState(() => _linkedOccasionIds = result.toList());
      _onChanged();
    }
  }

  Future<void> _deleteEntry() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Move entry to trash?'),
        content: const Text(
          'This entry will be moved to Recently Deleted and synced across your devices. You can restore it from the Journal view.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Move to trash'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    _autosaveTimer?.cancel();
    _dirty = false;
    final repo = ref.read(journalRepositoryProvider);
    if (repo != null && _persistedSnapshot != null) {
      await repo.softDeleteEntry(_entryId);
      ref.read(syncControllerProvider.notifier).scheduleDebouncedSync();
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _isDisposing = true;
    _autosaveTimer?.cancel();
    if (_dirty) {
      // Fire-and-forget synchronous flush before controller teardown.
      _saveNow(silent: true);
    }
    ref.read(vaultProvider.notifier).onBeforeLock = null;
    _titleController.dispose();
    _quillController.dispose();
    _editorFocusNode.dispose();
    _editorScrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.memoirColors;
    final settings = ref.watch(appSettingsProvider);
    final syncState = ref.watch(syncControllerProvider);
    final entryDateObj = MemoirDateFormats.fromDayKey(_entryDate);

    final bodyStyle = settings.useSerifBody
        ? MemoirTypography.serif(
            color: colors.primaryText,
            size: settings.journalFontSize,
            weight: 400,
            height: 1.60, // comfortable line height, not excessive
          )
        : MemoirTypography.sans(
            color: colors.primaryText,
            size: settings.journalFontSize,
            weight: 400,
            height: 1.58,
          );

    final quillStyles = DefaultStyles(
      paragraph: DefaultTextBlockStyle(
        bodyStyle,
        const HorizontalSpacing(0, 0),
        const VerticalSpacing(2, 4), // reduced from (6, 10) — natural paragraph gap
        const VerticalSpacing(0, 0),
        null,
      ),
      h1: DefaultTextBlockStyle(
        MemoirTypography.serif(
          color: colors.primaryText,
          size: settings.journalFontSize + 7,
          weight: 500,
          height: 1.35,
        ),
        const HorizontalSpacing(0, 0),
        const VerticalSpacing(14, 8),
        const VerticalSpacing(0, 0),
        null,
      ),
      h2: DefaultTextBlockStyle(
        MemoirTypography.serif(
          color: colors.primaryText,
          size: settings.journalFontSize + 4,
          weight: 500,
          height: 1.38,
        ),
        const HorizontalSpacing(0, 0),
        const VerticalSpacing(12, 6),
        const VerticalSpacing(0, 0),
        null,
      ),
      h3: DefaultTextBlockStyle(
        MemoirTypography.serif(
          color: colors.accent,
          size: settings.journalFontSize + 1.5,
          weight: 500,
          height: 1.45,
        ),
        const HorizontalSpacing(0, 0),
        const VerticalSpacing(14, 4),
        const VerticalSpacing(0, 0),
        null,
      ),
      quote: DefaultTextBlockStyle(
        MemoirTypography.serif(
          color: colors.secondaryText,
          size: settings.journalFontSize,
          weight: 400,
          height: 1.65,
          fontStyle: FontStyle.italic,
        ),
        const HorizontalSpacing(12, 0),
        const VerticalSpacing(8, 8),
        const VerticalSpacing(0, 0),
        BoxDecoration(
          border: Border(left: BorderSide(color: colors.accent, width: 2)),
        ),
      ),
      placeHolder: DefaultTextBlockStyle(
        bodyStyle.copyWith(color: colors.mutedText),
        const HorizontalSpacing(0, 0),
        const VerticalSpacing(6, 10),
        const VerticalSpacing(0, 0),
        null,
      ),
    );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): () =>
            _saveNow(),
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (_focusMode) {
            setState(() => _focusMode = false);
          } else {
            Navigator.of(context).maybePop();
          }
        },
      },
      child: PopScope(
        onPopInvokedWithResult: (_, _) async {
          if (_dirty) {
            await _saveNow(silent: true);
          }
        },
        child: Scaffold(
          body: SafeArea(
            child: Column(
              children: [
                // Minimal top chrome
                if (!_focusMode)
                  _buildTopBar(context, colors, entryDateObj, syncState)
                else
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 10,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        _AutosaveLabel(status: _saveStatus, syncState: syncState),
                        TextButton.icon(
                          onPressed: () => setState(() => _focusMode = false),
                          icon: Icon(
                            LucideIcons300.minimize2,
                            size: 15,
                            color: colors.mutedText,
                          ),
                          label: Text(
                            'Exit focus',
                            style: MemoirTypography.sans(
                              color: colors.mutedText,
                              size: 12.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                // Main spacious writing canvas
                Expanded(
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: MemoirLayout.maxWritingWidth,
                      ),
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: MemoirLayout.isMobile(context) ? 22 : 32,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (!_focusMode) ...[
                              const SizedBox(height: 10),
                              InkWell(
                                onTap: _pickDate,
                                borderRadius: BorderRadius.circular(6),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 4,
                                  ),
                                  child: Text(
                                    MemoirDateFormats.fullEditorialDateWithYear(
                                      entryDateObj,
                                    ),
                                    style: MemoirTypography.sans(
                                      color: colors.mutedText,
                                      size: 13,
                                      weight: 500,
                                    ),
                                  ),
                                ),
                              ),
                            ] else
                              const SizedBox(height: 16),

                            // Optional borderless serif title
                            TextField(
                              controller: _titleController,
                              style: MemoirTypography.serif(
                                color: colors.primaryText,
                                size: 28,
                                weight: 500,
                                height: 1.3,
                              ),
                              maxLines: null,
                              decoration: InputDecoration(
                                hintText: 'Title your day…',
                                hintStyle: MemoirTypography.serif(
                                  color: colors.mutedText.withValues(alpha: 0.7),
                                  size: 28,
                                  weight: 400,
                                ),
                                filled: false,
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                contentPadding: const EdgeInsets.symmetric(
                                  vertical: 8,
                                ),
                              ),
                            ),

                            if (!_focusMode) ...[
                              _buildMetaBar(colors, settings.showMoodSelector),
                              const SizedBox(height: 6),
                            ],

                            const MemoirDivider(opacity: 0.4),
                            const SizedBox(height: 10),

                            // Rich-text writing canvas
                            Expanded(
                              child: SelectionContainer.disabled(
                                child: QuillEditor(
                                  controller: _quillController,
                                  focusNode: _editorFocusNode,
                                  scrollController: _editorScrollController,
                                  config: QuillEditorConfig(
                                    placeholder: 'Begin wherever you are…',
                                    autoFocus: widget.existingEntry == null,
                                    expands: true,
                                    enableInteractiveSelection: true,
                                    enableSelectionToolbar: true,
                                    onLaunchUrl: _launchEntryUrl,
                                    padding: const EdgeInsets.only(bottom: 32),
                                    customStyles: quillStyles,
                                  ),
                                ),
                              ),
                            ),

                            // Encrypted image attachment strip
                            if (_attachments.isNotEmpty)
                              _buildAttachmentsStrip(colors),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),

                // Minimal formatting bar (hidden in focus mode)
                if (!_focusMode && _showToolbar)
                  _buildMinimalToolbar(colors),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar(
    BuildContext context,
    MemoirColors colors,
    DateTime entryDateObj,
    SyncStatusState syncState,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Back',
            onPressed: () async {
              await _saveNow(silent: true);
              if (context.mounted) Navigator.of(context).pop();
            },
            icon: const Icon(LucideIcons300.chevronLeft, size: 20),
          ),
          const Spacer(),
          _AutosaveLabel(status: _saveStatus, syncState: syncState),
          const SizedBox(width: 8),
          IconButton(
            tooltip: 'Attach encrypted image',
            onPressed: _pickAndEncryptImage,
            icon: Icon(LucideIcons300.image, size: 18, color: colors.secondaryText),
          ),
          IconButton(
            tooltip: _showToolbar ? 'Hide formatting' : 'Show formatting',
            onPressed: () => setState(() => _showToolbar = !_showToolbar),
            icon: Icon(
              LucideIcons300.penLine,
              size: 17.5,
              color: _showToolbar ? colors.accent : colors.mutedText,
            ),
          ),
          IconButton(
            tooltip: 'Focus mode',
            onPressed: () => setState(() => _focusMode = true),
            icon: Icon(
              LucideIcons300.maximize2,
              size: 17.5,
              color: colors.secondaryText,
            ),
          ),
          PopupMenuButton<String>(
            icon: Icon(Icons.more_horiz, size: 19, color: colors.secondaryText),
            color: colors.elevatedSurface,
            onSelected: (value) {
              if (value == 'template') {
                _insertDailyReflectionTemplate();
              } else if (value == 'tag') {
                _addTagDialog();
              } else if (value == 'delete') {
                _deleteEntry();
              }
            },
            itemBuilder: (ctx) => [
              const PopupMenuItem(
                value: 'template',
                child: Text('Insert daily reflection prompts'),
              ),
              const PopupMenuItem(
                value: 'tag',
                child: Text('Add tag'),
              ),
              if (_persistedSnapshot != null)
                const PopupMenuItem(
                  value: 'delete',
                  child: Text('Move to trash'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMetaBar(MemoirColors colors, bool showMood) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (showMood)
            PopupMenuButton<JournalMood?>(
              tooltip: 'Optional mood',
              color: colors.elevatedSurface,
              onSelected: (m) {
                setState(() => _mood = m);
                _onChanged();
              },
              itemBuilder: (_) => [
                const PopupMenuItem<JournalMood?>(
                  value: null,
                  child: Text('Clear mood'),
                ),
                ...JournalMood.values.map(
                  (m) => PopupMenuItem<JournalMood?>(
                    value: m,
                    child: Text(m.label),
                  ),
                ),
              ],
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: _mood != null ? colors.accentSubtle : colors.surface,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: _mood != null
                        ? colors.accent.withValues(alpha: 0.5)
                        : colors.divider,
                  ),
                ),
                child: Text(
                  _mood?.label ?? 'Mood',
                  style: MemoirTypography.sans(
                    color: _mood != null ? colors.accent : colors.mutedText,
                    size: 12,
                    weight: 500,
                  ),
                ),
              ),
            ),
          ..._tags.map(
            (tag) => Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: colors.divider),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '#$tag',
                    style: MemoirTypography.sans(
                      color: colors.secondaryText,
                      size: 12,
                    ),
                  ),
                  const SizedBox(width: 5),
                  GestureDetector(
                    onTap: () {
                      setState(
                        () => _tags = _tags.where((t) => t != tag).toList(),
                      );
                      _onChanged();
                    },
                    child: Icon(
                      LucideIcons300.x,
                      size: 12,
                      color: colors.mutedText,
                    ),
                  ),
                ],
              ),
            ),
          ),
          InkWell(
            onTap: _addTagDialog,
            borderRadius: BorderRadius.circular(999),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(LucideIcons300.tag, size: 12.5, color: colors.mutedText),
                  const SizedBox(width: 4),
                  Text(
                    'Add tag',
                    style: MemoirTypography.sans(
                      color: colors.mutedText,
                      size: 12,
                    ),
                  ),
                ],
              ),
            ),
          ),
          ..._buildCategoryAndLinkPills(colors),
        ],
      ),
    );
  }

  List<Widget> _buildCategoryAndLinkPills(MemoirColors colors) {
    final goals = ref.watch(activeGoalsProvider).asData?.value ?? const <GoalItem>[];
    final occasions =
        ref.watch(activeOccasionsProvider).asData?.value ?? const <OccasionItem>[];
    final showGoalLink =
        _hasCategory(EntryCategories.goals) || _linkedGoalIds.isNotEmpty;
    final showOccasionLink =
        _hasCategory(EntryCategories.occasions) || _linkedOccasionIds.isNotEmpty;

    return [
      Container(
        width: double.infinity,
        padding: const EdgeInsets.only(top: 6),
        child: Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              'Categorize this entry',
              style: MemoirTypography.sans(
                color: colors.mutedText,
                size: 11.5,
                weight: 500,
              ),
            ),
            ...EntryCategories.all.map((category) {
              final selected = _hasCategory(category);
              return InkWell(
                onTap: () => _toggleCategory(category),
                borderRadius: BorderRadius.circular(999),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: selected ? colors.accentSubtle : colors.surface,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: selected
                          ? colors.accent.withValues(alpha: 0.45)
                          : colors.cardBorder,
                      width: 0.9,
                    ),
                  ),
                    child: Text(
                      category,
                      style: MemoirTypography.sans(
                        color: selected
                            ? (colors.isDark
                                ? colors.accent
                                : colors.primaryText)
                            : colors.secondaryText,
                        size: 11.5,
                        weight: selected ? 600 : 400,
                      ),
                    ),
                ),
              );
            }),
            if (showGoalLink)
              InkWell(
                onTap: _pickLinkedGoals,
                borderRadius: BorderRadius.circular(999),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: colors.bronzeSubtle,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: colors.bronze.withValues(alpha: 0.45),
                      width: 0.9,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(LucideIcons300.target, size: 12, color: colors.bronze),
                      const SizedBox(width: 4),
                      Text(
                        _linkedGoalIds.isEmpty
                            ? 'Link goal'
                            : 'Goals (${_linkedGoalIds.length})',
                        style: MemoirTypography.sans(
                          color: colors.bronze,
                          size: 11.5,
                          weight: 600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            if (showOccasionLink)
              InkWell(
                onTap: _pickLinkedOccasions,
                borderRadius: BorderRadius.circular(999),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: colors.bronzeSubtle,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: colors.bronze.withValues(alpha: 0.45),
                      width: 0.9,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        LucideIcons300.sparkles,
                        size: 12,
                        color: colors.bronze,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        _linkedOccasionIds.isEmpty
                            ? 'Link occasion'
                            : 'Occasions (${_linkedOccasionIds.length})',
                        style: MemoirTypography.sans(
                          color: colors.bronze,
                          size: 11.5,
                          weight: 600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
      if (_linkedGoalIds.isNotEmpty || _linkedOccasionIds.isNotEmpty)
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            ..._linkedGoalIds.map((id) {
              final title = goals
                      .where((g) => g.id == id)
                      .map((g) => g.title)
                      .firstOrNull ??
                  'Linked goal';
              return _LinkedRecordPill(
                icon: LucideIcons300.target,
                label: title,
                colors: colors,
                onRemove: () {
                  setState(() => _linkedGoalIds.remove(id));
                  _onChanged();
                },
              );
            }),
            ..._linkedOccasionIds.map((id) {
              final name = occasions
                      .where((o) => o.id == id)
                      .map((o) => o.name)
                      .firstOrNull ??
                  'Linked occasion';
              return _LinkedRecordPill(
                icon: LucideIcons300.sparkles,
                label: name,
                colors: colors,
                onRemove: () {
                  setState(() => _linkedOccasionIds.remove(id));
                  _onChanged();
                },
              );
            }),
          ],
        ),
    ];
  }

  Widget _buildAttachmentsStrip(MemoirColors colors) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14, top: 8),
      child: SizedBox(
        height: 82,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: _attachments.length,
          separatorBuilder: (_, _) => const SizedBox(width: 10),
          itemBuilder: (ctx, index) {
            final att = _attachments[index];
            final bytes = _decryptedThumbnails[att.id];
            return Stack(
              children: [
                GestureDetector(
                  onTap: bytes == null
                      ? null
                      : () {
                          showDialog<void>(
                            context: context,
                            builder: (_) => Dialog(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(
                                  MemoirLayout.radiusMd,
                                ),
                                child: InteractiveViewer(
                                  child: Image.memory(bytes),
                                ),
                              ),
                            ),
                          );
                        },
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(MemoirLayout.radiusSm),
                    child: Container(
                      width: 82,
                      height: 82,
                      color: colors.surface,
                      child: bytes != null
                          ? Image.memory(bytes, fit: BoxFit.cover)
                          : Center(
                              child: Icon(
                                LucideIcons300.image,
                                size: 20,
                                color: colors.mutedText,
                              ),
                            ),
                    ),
                  ),
                ),
                Positioned(
                  top: 4,
                  right: 4,
                  child: GestureDetector(
                    onTap: () => _removeAttachment(att),
                    child: Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        color: colors.background.withValues(alpha: 0.8),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        LucideIcons300.x,
                        size: 12,
                        color: colors.primaryText,
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Future<void> _launchEntryUrl(String rawUrl) async {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return;
    final normalized = trimmed.contains('://') || trimmed.startsWith('mailto:')
        ? trimmed
        : 'https://$trimmed';
    final uri = Uri.tryParse(normalized);
    if (uri == null) return;
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open link: $trimmed')),
      );
    }
  }

  Widget _buildMinimalToolbar(MemoirColors colors) {
    // Integrated Cream & Navy toolbar — blends with the editor surface,
    // no disconnected white panel. QuillSimpleToolbar handles horizontal
    // scrolling natively when multiRowsDisplay is false; do not wrap it in an
    // outer horizontal SingleChildScrollView (which gives unbounded width).
    final isDark = colors.isDark;

    Widget toolbar = QuillSimpleToolbar(
      controller: _quillController,
      config: QuillSimpleToolbarConfig(
        color: colors.surface,
        sectionDividerColor: colors.divider,
        sectionDividerSpace: 6,
        buttonOptions: QuillSimpleToolbarButtonOptions(
          base: QuillToolbarBaseButtonOptions(
            iconTheme: QuillIconTheme(
              iconButtonSelectedData: IconButtonData(
                color: colors.onAccent,
                hoverColor: colors.accent.withValues(alpha: 0.18),
              ),
              iconButtonUnselectedData: IconButtonData(
                color: colors.primaryText,
                disabledColor: isDark ? colors.mutedText : null,
                hoverColor: colors.accentSubtle,
              ),
            ),
          ),
          selectHeaderStyleDropdownButton: isDark
              ? QuillToolbarSelectHeaderStyleDropdownButtonOptions(
                  textStyle: MemoirTypography.sans(
                    color: colors.primaryText,
                    size: 13,
                    weight: 500,
                  ),
                )
              : const QuillToolbarSelectHeaderStyleDropdownButtonOptions(),
        ),
        multiRowsDisplay: false,
        showFontFamily: false,
        showFontSize: false,
        showColorButton: false,
        showBackgroundColorButton: false,
        showInlineCode: false,
        showCodeBlock: false,
        showSubscript: false,
        showSuperscript: false,
        showSearchButton: false,
        showStrikeThrough: false,
        showListCheck: false,
        showIndent: false,
        showClearFormat: false,
        showAlignmentButtons: false,
        showDividers: true,
        showBoldButton: true,
        showItalicButton: true,
        showUnderLineButton: true,
        showHeaderStyle: true,
        showListBullets: true,
        showListNumbers: true,
        showQuote: true,
        showLink: true,
        showUndo: true,
        showRedo: true,
      ),
    );

    if (isDark) {
      final baseTheme = Theme.of(context);
      toolbar = Theme(
        data: baseTheme.copyWith(
          iconTheme: IconThemeData(color: colors.primaryText),
          menuTheme: MenuThemeData(
            style: MenuStyle(
              backgroundColor: WidgetStatePropertyAll(colors.elevatedSurface),
              surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
              side: WidgetStatePropertyAll(
                BorderSide(color: colors.cardBorder),
              ),
              shape: WidgetStatePropertyAll(
                RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(MemoirLayout.radiusMd),
                ),
              ),
            ),
          ),
          menuButtonTheme: MenuButtonThemeData(
            style: ButtonStyle(
              foregroundColor: WidgetStateProperty.resolveWith((states) {
                if (states.contains(WidgetState.disabled)) {
                  return colors.mutedText;
                }
                return colors.primaryText;
              }),
              overlayColor: WidgetStatePropertyAll(colors.accentSubtle),
            ),
          ),
        ),
        child: toolbar,
      );
    }

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(
          top: BorderSide(color: colors.divider, width: 0.75),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: MemoirLayout.maxWritingWidth,
          ),
          child: toolbar,
        ),
      ),
    );
  }
}

class _AutosaveLabel extends StatelessWidget {
  const _AutosaveLabel({required this.status, required this.syncState});

  final _SaveStatus status;
  final SyncStatusState syncState;

  @override
  Widget build(BuildContext context) {
    return switch (status) {
      _SaveStatus.saving => const MemoirStatusPill(
          label: 'Saving…',
          tone: MemoirStatusTone.accent,
        ),
      _SaveStatus.error => const MemoirStatusPill(
          label: 'Save failed',
          tone: MemoirStatusTone.error,
        ),
      _SaveStatus.saved => switch (syncState.status) {
          SyncOverallStatus.syncing => const MemoirStatusPill(
              label: 'Syncing…',
              tone: MemoirStatusTone.accent,
            ),
          SyncOverallStatus.synced => const MemoirStatusPill(
              label: 'Synced',
              tone: MemoirStatusTone.success,
            ),
          SyncOverallStatus.offline => const MemoirStatusPill(
              label: 'Saved offline',
              tone: MemoirStatusTone.neutral,
            ),
          _ => const MemoirStatusPill(
              label: 'Saved',
              tone: MemoirStatusTone.success,
            ),
        },
      _SaveStatus.idle => const SizedBox.shrink(),
    };
  }
}

class _LinkedRecordPill extends StatelessWidget {
  const _LinkedRecordPill({
    required this.icon,
    required this.label,
    required this.colors,
    required this.onRemove,
  });

  final IconData icon;
  final String label;
  final MemoirColors colors;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: colors.cardBorder, width: 0.9),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: colors.bronze),
          const SizedBox(width: 5),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 160),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: MemoirTypography.sans(
                color: colors.primaryText,
                size: 11.5,
                weight: 500,
              ),
            ),
          ),
          const SizedBox(width: 4),
          GestureDetector(
            onTap: onRemove,
            child: Icon(LucideIcons300.x, size: 12, color: colors.mutedText),
          ),
        ],
      ),
    );
  }
}
