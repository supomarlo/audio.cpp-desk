import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/audio_transcoder.dart';
import '../../core/glyph.dart';
import '../../localization/strings.dart';
import '../../models/voice_collection.dart';
import '../../models/voice_entry.dart';
import '../../providers/app_providers.dart';
import '../../providers/library_providers.dart';
import '../../providers/player_providers.dart';
import '../common/audition_button.dart';

/// 音色列表副标题：语言 · 描述（有则显示，过长省略）。
Widget? _voiceSubtitle(BuildContext context, VoiceEntry v) {
  final lang = v.language?.trim() ?? '';
  final desc = v.description?.trim() ?? '';
  final parts = <String>[
    if (lang.isNotEmpty) lang,
    if (desc.isNotEmpty) desc,
  ];
  if (parts.isEmpty) return null;
  return Text(
    parts.join(' · '),
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: Theme.of(context).textTheme.bodySmall,
  );
}

class VoicesPage extends ConsumerWidget {
  const VoicesPage({super.key});

  Future<void> _addVoice(WidgetRef ref, BuildContext context) async {
    final result = await showDialog<_NewVoiceData>(
      context: context,
      builder: (_) => const _AddVoiceDialog(),
    );
    if (result == null) return;
    final dict = ref.read(stringsProvider);
    var sourcePath = result.sourcePath;
    File? tmp;
    if (p.extension(sourcePath).toLowerCase() != '.wav') {
      // 非 WAV 先解码为标准 PCM WAV（保留源采样率/声道，保真）。
      final paths = ref.read(appPathsProvider);
      final transcoder =
          AudioTranscoder(tmpDir: paths.tmpDir, appRoot: paths.appRoot);
      final tool = await transcoder.toolPath();
      if (tool == null) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text(dict['workbench.wavOnly'] ??
                  'Only WAV audio is supported')));
        }
        return;
      }
      try {
        tmp = await transcoder.toWav(sourcePath, tool);
        sourcePath = tmp.path;
      } on AudioTranscodeException catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text(
                  '${dict['workbench.transcodeFailed'] ?? 'Audio transcode failed'}: ${e.message}')));
        }
        return;
      }
    }
    try {
      await ref.read(voiceLibraryProvider.notifier).createFromFile(
            name: result.name,
            sourcePath: sourcePath,
            text: result.text,
            description: result.description,
            language: result.language,
            collectionId: result.collectionId,
          );
    } finally {
      if (tmp != null) {
        try {
          if (tmp.existsSync()) tmp.deleteSync();
        } catch (_) {}
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(voiceLibraryProvider);
    final dict = ref.watch(stringsProvider);
    final expanded = ref.watch(voiceCollectionExpandedProvider);
    final unfiledOpen = ref.watch(voiceUnfiledExpandedProvider);

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(dict['voices.title'] ?? 'Voice Library',
                    style: Theme.of(context).textTheme.headlineSmall),
              ),
              TextButton.icon(
                onPressed: () => _newCollection(ref, context),
                icon: const Icon(Icons.create_new_folder_outlined),
                label: Text(dict['collection.new'] ?? 'New collection'),
              ),
              const SizedBox(width: 8),
              TextButton.icon(
                onPressed: () => _addVoice(ref, context),
                icon: const Icon(Icons.add),
                label: Text(dict['voices.add'] ?? 'Add'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: _buildSections(
              ref,
              context,
              state.voices,
              state.collections,
              expanded,
              unfiledOpen,
              dict,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSections(
    WidgetRef ref,
    BuildContext context,
    List<VoiceEntry> voices,
    List<VoiceCollection> collections,
    Set<String> expanded,
    bool unfiledOpen,
    Map<String, String> dict,
  ) {
    if (voices.isEmpty && collections.isEmpty) {
      return _emptyState(dict);
    }

    final validIds = collections.map((c) => c.id).toSet();
    final grouped = <String?, List<VoiceEntry>>{};
    for (final v in voices) {
      final cid = v.collectionId;
      final key = (cid != null && validIds.contains(cid)) ? cid : null;
      grouped.putIfAbsent(key, () => []).add(v);
    }

    final children = <Widget>[];
    final unfiled = grouped[null] ?? const <VoiceEntry>[];
    if (unfiled.isNotEmpty) {
      children.add(InkWell(
        onTap: () => ref
            .read(voiceUnfiledExpandedProvider.notifier)
            .state = !unfiledOpen,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              Icon(unfiledOpen ? Icons.expand_less : Icons.expand_more,
                  size: 18),
              const SizedBox(width: 2),
              Text(dict['collection.none'] ?? 'Unfiled',
                  style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(width: 6),
              Text('(${unfiled.length})',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Colors.grey,
                      )),
            ],
          ),
        ),
      ));
      if (unfiledOpen) children.add(_voiceGrid(ref, context, unfiled));
    }

    for (final c in collections) {
      final list = grouped[c.id] ?? const <VoiceEntry>[];
      final open = expanded.contains(c.id);
      children.add(InkWell(
        onTap: () {
          final next = Set<String>.of(expanded);
          if (open) {
            next.remove(c.id);
          } else {
            next.add(c.id);
          }
          ref.read(voiceCollectionExpandedProvider.notifier).state = next;
        },
        child: Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 2),
          child: Row(
            children: [
              Icon(open ? Icons.expand_less : Icons.expand_more, size: 18),
              const Icon(Icons.folder_outlined, size: 18),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  c.name.isEmpty
                      ? (dict['collection.unnamed'] ?? 'Collection')
                      : c.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              if (c.note.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Tooltip(
                    message: c.note,
                    child: const Icon(Icons.sticky_note_2_outlined, size: 16),
                  ),
                ),
              IconButton(
                icon: const Icon(Icons.edit_outlined, size: 18),
                tooltip: dict['collection.rename'] ?? 'Rename collection',
                onPressed: () => _renameCollection(ref, context, c),
              ),
              IconButton(
                icon: const Icon(Icons.delete_outline, size: 18),
                tooltip: dict['collection.delete'] ?? 'Delete collection',
                onPressed: () => _deleteCollection(ref, context, c),
              ),
            ],
          ),
        ),
      ));
      if (open) {
        if (list.isEmpty) {
          children.add(Padding(
            padding: const EdgeInsets.only(left: 26, bottom: 8),
            child: Text(
              dict['voices.collection.empty'] ??
                  'No voices in this collection',
              style: const TextStyle(color: Colors.grey),
            ),
          ));
        } else {
          children.add(_voiceGrid(ref, context, list));
        }
      }
    }

    if (children.isEmpty) {
      return Center(
        child: Text(
          dict['voices.collection.empty'] ?? 'No voices in this collection',
          style: const TextStyle(color: Colors.grey),
        ),
      );
    }
    return ListView(padding: EdgeInsets.zero, children: children);
  }

  Widget _voiceGrid(
    WidgetRef ref,
    BuildContext context,
    List<VoiceEntry> voices,
  ) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = (constraints.maxWidth / 300).floor().clamp(1, 6);
        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 8),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: cols,
            mainAxisExtent: 72,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
          ),
          itemCount: voices.length,
          itemBuilder: (context, i) => _VoiceCard(
            voice: voices[i],
            onEdit: () => showDialog<void>(
              context: context,
              builder: (_) => _ManageVoiceDialog(voice: voices[i]),
            ),
            onDelete: () => _confirmDelete(context, ref, voices[i]),
            onMove: () => _moveVoice(ref, context, voices[i]),
          ),
        );
      },
    );
  }

  Widget _emptyState(Map<String, String> dict) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.record_voice_over, size: 48, color: Colors.grey),
          const SizedBox(height: 12),
          Text(dict['voices.empty'] ?? 'No voices'),
          const SizedBox(height: 4),
          Text(
            dict['voices.emptyHint'] ??
                'Click "Add" at the top right to create a voice.',
            style: const TextStyle(color: Colors.grey),
          ),
        ],
      ),
    );
  }

  Future<String?> _askCollectionName(
    WidgetRef ref,
    BuildContext context,
    String title, {
    String initial = '',
  }) async {
    final dict = ref.read(stringsProvider);
    final ctrl = TextEditingController(text: initial);
    try {
      return await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: TextField(
            controller: ctrl,
            autofocus: true,
            decoration: InputDecoration(
              labelText: dict['collection.label'] ?? 'Collection',
              border: const OutlineInputBorder(),
            ),
            onSubmitted: (v) => Navigator.pop(ctx, v),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(dict['common.cancel'] ?? 'Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text),
              child: Text(dict['common.save'] ?? 'Save'),
            ),
          ],
        ),
      );
    } finally {
      ctrl.dispose();
    }
  }

  Future<void> _newCollection(WidgetRef ref, BuildContext context) async {
    final dict = ref.read(stringsProvider);
    final name = await _askCollectionName(
      ref,
      context,
      dict['collection.new'] ?? 'New collection',
    );
    if (name == null || name.trim().isEmpty) return;
    ref.read(voiceLibraryProvider.notifier).createCollection(name);
  }

  Future<void> _renameCollection(
    WidgetRef ref,
    BuildContext context,
    VoiceCollection c,
  ) async {
    final dict = ref.read(stringsProvider);
    final name = await _askCollectionName(
      ref,
      context,
      dict['collection.rename'] ?? 'Rename collection',
      initial: c.name,
    );
    if (name == null || name.trim().isEmpty) return;
    await ref.read(voiceLibraryProvider.notifier).renameCollection(c.id, name);
  }

  Future<void> _deleteCollection(
    WidgetRef ref,
    BuildContext context,
    VoiceCollection c,
  ) async {
    final dict = ref.read(stringsProvider);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(dict['collection.delete'] ?? 'Delete collection'),
        content: Text(dict['voices.collection.deleteConfirm'] ??
            'Remove this collection? Its voices are kept as unfiled.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(dict['common.cancel'] ?? 'Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(dict['common.delete'] ?? 'Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(voiceLibraryProvider.notifier).deleteCollection(c.id);
    final expanded = ref.read(voiceCollectionExpandedProvider);
    if (expanded.contains(c.id)) {
      final next = Set<String>.of(expanded)..remove(c.id);
      ref.read(voiceCollectionExpandedProvider.notifier).state = next;
    }
  }

  Future<void> _moveVoice(
    WidgetRef ref,
    BuildContext context,
    VoiceEntry v,
  ) async {
    final dict = ref.read(stringsProvider);
    final collections = ref.read(voiceLibraryProvider).collections;
    final result = await showDialog<String?>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(dict['collection.move'] ?? 'Move to collection'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, ''),
            child: Text(dict['collection.none'] ?? 'Unfiled'),
          ),
          for (final c in collections)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, c.id),
              child: Text(
                c.name.isNotEmpty
                    ? c.name
                    : (dict['collection.unnamed'] ?? 'Collection'),
              ),
            ),
        ],
      ),
    );
    if (result == null) return;
    await ref
        .read(voiceLibraryProvider.notifier)
        .setVoiceCollection(v.id, result.isEmpty ? null : result);
  }

Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    VoiceEntry v,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final dict = ref.read(stringsProvider);
        return AlertDialog(
          title: Text(dict['voices.deleteTitle'] ?? 'Delete voice'),
          content: Text(
              trF(ref, 'voices.deleteConfirm', {'name': v.name})),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(dict['common.cancel'] ?? 'Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(dict['common.delete'] ?? 'Delete'),
            ),
          ],
        );
      },
    );
    if (ok == true) {
      await ref.read(voiceLibraryProvider.notifier).remove(v.id);
    }
  }
}

class _VoiceCard extends ConsumerWidget {
  const _VoiceCard({
    required this.voice,
    required this.onEdit,
    required this.onDelete,
    required this.onMove,
  });

  final VoiceEntry voice;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onMove;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dict = ref.watch(stringsProvider);
    final v = voice;
    final hasAudio = (v.audioPath ?? '').isNotEmpty;
    final subtitle = _voiceSubtitle(context, v);
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onEdit,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
          child: Row(
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor:
                    Theme.of(context).colorScheme.primaryContainer,
                child: Text(
                  firstGlyph(v.name) ?? '?',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onPrimaryContainer,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      v.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    if (subtitle != null) subtitle,
                  ],
                ),
              ),
              if (hasAudio)
                AuditionButton(path: v.audioPath, title: v.name),
              PopupMenuButton<String>(
                tooltip: '',
                icon: const Icon(Icons.more_vert, size: 20),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                onSelected: (val) {
                  if (val == 'move') onMove();
                  if (val == 'edit') onEdit();
                  if (val == 'delete') onDelete();
                },
                itemBuilder: (context) => [
                  PopupMenuItem(
                    value: 'edit',
                    child: Row(
                      children: [
                        const Icon(Icons.edit_outlined, size: 18),
                        const SizedBox(width: 8),
                        Text(dict['voices.editTooltip'] ?? 'Edit'),
                      ],
                    ),
                  ),
                  PopupMenuItem(
                    value: 'move',
                    child: Row(
                      children: [
                        const Icon(Icons.drive_file_move_outline, size: 18),
                        const SizedBox(width: 8),
                        Text(dict['collection.move'] ?? 'Move to collection'),
                      ],
                    ),
                  ),
                  PopupMenuItem(
                    value: 'delete',
                    child: Row(
                      children: [
                        const Icon(Icons.delete_outline, size: 18),
                        const SizedBox(width: 8),
                        Text(dict['voices.deleteTooltip'] ?? 'Delete'),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NewVoiceData {
  const _NewVoiceData(
      {required this.name,
      required this.sourcePath,
      this.text,
      this.description,
      this.language,
      this.collectionId});
  final String name;
  final String sourcePath;
  final String? text;
  final String? description;
  final String? language;
  final String? collectionId;
}

class _ManageVoiceDialog extends ConsumerStatefulWidget {
  const _ManageVoiceDialog({required this.voice});

  final VoiceEntry voice;

  @override
  ConsumerState<_ManageVoiceDialog> createState() =>
      _ManageVoiceDialogState();
}

class _ManageVoiceDialogState extends ConsumerState<_ManageVoiceDialog> {
  late final _nameCtrl = TextEditingController(text: widget.voice.name);
  late final _textCtrl = TextEditingController(text: widget.voice.text ?? '');
  late final _descCtrl =
      TextEditingController(text: widget.voice.description ?? '');
  late final _languageCtrl =
      TextEditingController(text: widget.voice.language ?? '');
  late String _collectionValue = widget.voice.collectionId ?? '';

  @override
  void dispose() {
    _nameCtrl.dispose();
    _textCtrl.dispose();
    _descCtrl.dispose();
    _languageCtrl.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    final dict = ref.read(stringsProvider);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(dict['voices.deleteTitle'] ?? 'Delete voice'),
        content: Text(trF(ref, 'voices.deleteConfirm',
            {'name': widget.voice.name})),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(dict['common.cancel'] ?? 'Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(dict['common.delete'] ?? 'Delete'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await ref.read(voiceLibraryProvider.notifier).remove(widget.voice.id);
      if (mounted) Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dict = ref.read(stringsProvider);
    final collections = ref.watch(voiceLibraryProvider).collections;
    final collectionValue = collections.any((c) => c.id == _collectionValue)
        ? _collectionValue
        : '';
    return AlertDialog(
      title: Text(dict['voices.editLabel'] ?? 'Edit'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _nameCtrl,
              decoration: InputDecoration(
                labelText: dict['voices.name'] ?? 'Name *',
                helperText: dict['voices.nameHelper'] ?? 'Required, used as an identifier for the reference voice',
                border: const OutlineInputBorder(),
              ),
              autofocus: true,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _languageCtrl,
              decoration: InputDecoration(
                labelText: dict['voices.langLabel'] ?? 'Language (optional)',
                helperText: dict['voices.langHelper'] ?? 'e.g. zh / en / ja',
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            InputDecorator(
              decoration: InputDecoration(
                labelText: dict['collection.label'] ?? 'Collection',
                border: const OutlineInputBorder(),
                isDense: true,
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  value: collectionValue,
                  isExpanded: true,
                  isDense: true,
                  items: [
                    DropdownMenuItem(
                      value: '',
                      child: Text(dict['collection.none'] ?? 'Unfiled'),
                    ),
                    for (final c in collections)
                      DropdownMenuItem(
                        value: c.id,
                        child: Text(
                          c.name.isEmpty
                              ? (dict['collection.unnamed'] ?? 'Collection')
                              : c.name,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (v) =>
                      setState(() => _collectionValue = v ?? ''),
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _textCtrl,
              decoration: InputDecoration(
                labelText: dict['voices.textLabel'] ?? 'Reference text (optional)',
                helperText: dict['voices.textHelper'] ?? 'Audio transcript, useful as a reference for voice cloning',
                border: const OutlineInputBorder(),
              ),
              maxLines: 2,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _descCtrl,
              decoration: InputDecoration(
                labelText: dict['voices.descLabel'] ?? 'Description (optional)',
                border: const OutlineInputBorder(),
              ),
              maxLength: 128,
              maxLines: 2,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          style: TextButton.styleFrom(
            foregroundColor: Theme.of(context).colorScheme.error,
          ),
          onPressed: _delete,
          child: Text(dict['common.delete'] ?? 'Delete'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(dict['common.cancel'] ?? 'Cancel'),
        ),
        FilledButton(
          onPressed: () async {
            final name = _nameCtrl.text.trim();
            if (name.isEmpty) return;
            final ctrl = ref.read(voiceLibraryProvider.notifier);
            await ctrl.update(
                  widget.voice.id,
                  name: name,
                  text: _textCtrl.text,
                  description: _descCtrl.text,
                  language: _languageCtrl.text,
                );
            await ctrl.setVoiceCollection(
              widget.voice.id,
              collectionValue.isEmpty ? null : collectionValue,
            );
            if (context.mounted) Navigator.pop(context);
          },
          child: Text(dict['common.save'] ?? 'Save'),
        ),
      ],
    );
  }
}

class _AddVoiceDialog extends ConsumerStatefulWidget {
  const _AddVoiceDialog();

  @override
  ConsumerState<_AddVoiceDialog> createState() => _AddVoiceDialogState();
}

class _AddVoiceDialogState extends ConsumerState<_AddVoiceDialog> {
  final _nameCtrl = TextEditingController();
  final _textCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _languageCtrl = TextEditingController();
  late String _collectionValue = '';
  String? _selectedPath;

  @override
  void initState() {
    super.initState();
    // 语言默认按软件当前语言，可选。
    _languageCtrl.text = ref.read(localeProvider).code;
  }

  @override
  void dispose() {
    // 弹窗关闭（取消/保存/点空白）时，若正在试听本弹窗的音频则中止。
    final player = ref.read(audioPlayerProvider);
    if (_selectedPath != null && player.currentPath == _selectedPath) {
      player.stop();
    }
    _nameCtrl.dispose();
    _textCtrl.dispose();
    _descCtrl.dispose();
    _languageCtrl.dispose();
    super.dispose();
  }

  InputDecoration _dec(String label, {String? helper}) => InputDecoration(
        labelText: label,
        helperText: helper,
        border: const OutlineInputBorder(),
      );

  Future<void> _pickFile() async {
    // 与 ASR 一致：WAV / MP3 / FLAC / M4A / AAC（非 WAV 在保存时转成 WAV）。
    const typeGroup = XTypeGroup(
        label: 'Audio', extensions: ['wav', 'mp3', 'flac', 'm4a', 'aac']);
    final file = await openFile(acceptedTypeGroups: [typeGroup]);
    if (file == null) return;
    setState(() => _selectedPath = file.path);
  }

  @override
  Widget build(BuildContext context) {
    final dict = ref.read(stringsProvider);
    final collections = ref.watch(voiceLibraryProvider).collections;
    final collectionValue = collections.any((c) => c.id == _collectionValue)
        ? _collectionValue
        : '';
    final path = _selectedPath;
    return AlertDialog(
      title: Text(dict['voices.addTitle'] ?? 'Add voice'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: _nameCtrl,
                decoration: _dec(dict['voices.name'] ?? 'Name *',
                    helper: dict['voices.nameHelper'] ?? 'Required, used as an identifier for the reference voice'),
                autofocus: true,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _languageCtrl,
                decoration: _dec(dict['voices.langLabel'] ?? 'Language (optional)',
                    helper: dict['voices.langHelper'] ?? 'e.g. zh / en / ja'),
              ),
              const SizedBox(height: 12),
              InputDecorator(
                decoration: InputDecoration(
                  labelText: dict['collection.label'] ?? 'Collection',
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: collectionValue,
                    isExpanded: true,
                    isDense: true,
                    items: [
                      DropdownMenuItem(
                        value: '',
                        child: Text(dict['collection.none'] ?? 'Unfiled'),
                      ),
                      for (final c in collections)
                        DropdownMenuItem(
                          value: c.id,
                          child: Text(
                            c.name.isEmpty
                                ? (dict['collection.unnamed'] ?? 'Collection')
                                : c.name,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (v) =>
                        setState(() => _collectionValue = v ?? ''),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      path == null
                          ? (dict['voices.noFile'] ?? 'No reference audio selected')
                          : p.basename(path),
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: _pickFile,
                    icon: const Icon(Icons.folder_open),
                    label: Text(dict['voices.pickFile'] ?? 'Choose file'),
                  ),
                  AuditionButton(
                    path: path,
                    title: _nameCtrl.text.trim(),
                  ),
                ],
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.only(top: 4, left: 4),
                  child: Text(
                    dict['voices.audioTypes'] ??
                        'WAV / MP3 / FLAC / M4A / AAC',
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: Colors.grey),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _textCtrl,
                decoration: _dec(dict['voices.textLabel'] ?? 'Reference text (optional)',
                    helper: dict['voices.textHelper'] ?? 'Audio transcript, useful as a reference for voice cloning'),
                maxLines: 2,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _descCtrl,
                decoration: _dec(dict['voices.descLabel'] ?? 'Description (optional)'),
                maxLength: 128,
                maxLines: 2,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(dict['common.cancel'] ?? 'Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final name = _nameCtrl.text.trim();
            if (name.isEmpty || path == null) return;
            final text = _textCtrl.text.trim();
            final description = _descCtrl.text.trim();
            Navigator.pop(
              context,
              _NewVoiceData(
                name: name,
                sourcePath: path,
                text: text.isEmpty ? null : text,
                description: description.isEmpty ? null : description,
                language: _languageCtrl.text.trim().isEmpty
                    ? null
                    : _languageCtrl.text.trim(),
                collectionId:
                    collectionValue.isEmpty ? null : collectionValue,
              ),
            );
          },
          child: Text(dict['common.save'] ?? 'Save'),
        ),
      ],
    );
  }
}