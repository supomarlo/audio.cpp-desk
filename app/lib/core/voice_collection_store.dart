import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../models/voice_collection.dart';
import 'app_paths.dart';

/// 音色集合元数据存储。
///
/// 文件：`<数据目录>/voice_collections.json`，`version: 1`。
/// 成员关系不在这里维护，而是记录在 `voice_library.json` 每个音色的
/// `collection_id` 上，避免两处数据不一致。
class VoiceCollectionStore {
  VoiceCollectionStore(this.paths);

  final AppPaths paths;

  File get _file =>
      File(p.join(paths.dataDir.path, 'voice_collections.json'));

  List<VoiceCollection> load() {
    if (!_file.existsSync()) return const [];
    try {
      final raw =
          jsonDecode(_file.readAsStringSync()) as Map<String, dynamic>;
      final list = raw['collections'] as List<dynamic>? ?? [];
      final out = list
          .map((e) =>
              VoiceCollection.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      out.sort((a, b) => a.createdAtMs.compareTo(b.createdAtMs));
      return out;
    } catch (_) {
      return const [];
    }
  }

  void save(List<VoiceCollection> collections) {
    _file.parent.createSync(recursive: true);
    _file.writeAsStringSync(jsonEncode({
      'version': 1,
      'collections': [for (final c in collections) c.toJson()],
    }));
  }
}
