/// Onde o usuário parou num item.
///
/// - PDF e quadrinhos: [position] é o índice da página (base 0) e [total] o
///   número de páginas.
/// - EPUB: [position] é o capítulo (índice no spine), [offset] a fração
///   rolada dentro dele (0 a 1) e [total] o número de capítulos.
class ReadingProgress {
  const ReadingProgress({
    required this.position,
    required this.total,
    this.offset = 0,
    required this.updatedAt,
  });

  final int position;
  final int total;
  final double offset;
  final DateTime updatedAt;

  /// Progresso de 0 a 1.
  double get fraction {
    if (total <= 0) return 0;
    if (total == 1) return offset.clamp(0, 1).toDouble();
    return ((position + offset.clamp(0, 1)) / total).clamp(0, 1).toDouble();
  }

  bool get finished => total > 0 && position >= total - 1 && (total == 1 ? offset >= 0.98 : true);

  Map<String, Object?> toJson() => {
        'position': position,
        'total': total,
        'offset': offset,
        'updatedAt': updatedAt.toIso8601String(),
      };

  static ReadingProgress? fromJson(Object? json) {
    if (json is! Map) return null;
    return ReadingProgress(
      position: (json['position'] as num?)?.toInt() ?? 0,
      total: (json['total'] as num?)?.toInt() ?? 0,
      offset: (json['offset'] as num?)?.toDouble() ?? 0,
      updatedAt: DateTime.tryParse(json['updatedAt'] as String? ?? '') ?? DateTime.now(),
    );
  }
}
