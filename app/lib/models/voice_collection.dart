/// 音色集合：只存元数据；成员关系由 [VoiceEntry.collectionId] 维护。
///
/// 与历史会话集合是两个独立概念，使用独立存储文件，不共用
/// `history/collections/`。
class VoiceCollection {
  VoiceCollection({
    required this.id,
    this.name = '',
    this.note = '',
    required this.createdAtMs,
    required this.updatedAtMs,
  });

  final String id;
  String name;
  String note;
  final int createdAtMs;
  int updatedAtMs;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'note': note,
        'created_at_ms': createdAtMs,
        'updated_at_ms': updatedAtMs,
      };

  static VoiceCollection fromJson(Map<String, dynamic> j) => VoiceCollection(
        id: j['id'] as String? ?? '',
        name: j['name'] as String? ?? '',
        note: j['note'] as String? ?? '',
        createdAtMs: (j['created_at_ms'] as num?)?.toInt() ?? 0,
        updatedAtMs: (j['updated_at_ms'] as num?)?.toInt() ?? 0,
      );
}
