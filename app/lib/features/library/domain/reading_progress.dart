/// Onde o usuário parou num item.
///
/// - PDF e quadrinhos: [position] é o índice da página (base 0) e [total] o
///   número de páginas.
/// - EPUB: [position] é o capítulo (índice no spine), [offset] a fração
///   lida dentro dele (0 a 1), [textOffset] o caractere do capítulo no topo
///   da página (o que de fato marca o lugar: sobrevive a trocar a fonte ou
///   girar a tela) e [total] o número de capítulos.
///
/// [percent] é o progresso no livro todo (0 a 1) calculado pelo leitor, que
/// sabe o tamanho de cada capítulo; é o que a barra da biblioteca mostra.
class ReadingProgress {
  const ReadingProgress({
    required this.position,
    required this.total,
    this.offset = 0,
    this.textOffset,
    this.percent,
    required this.updatedAt,
  });

  final int position;
  final int total;
  final double offset;
  final int? textOffset;
  final double? percent;
  final DateTime updatedAt;

  /// Progresso de 0 a 1.
  double get fraction {
    if (percent != null) return percent!.clamp(0, 1).toDouble();
    if (total <= 0) return 0;
    if (total == 1) return offset.clamp(0, 1).toDouble();
    return ((position + offset.clamp(0, 1)) / total).clamp(0, 1).toDouble();
  }

  bool get finished => total > 0 && position >= total - 1 && (total == 1 ? offset >= 0.98 : true);

  Map<String, Object?> toJson() => {
        'position': position,
        'total': total,
        'offset': offset,
        if (textOffset != null) 'textOffset': textOffset,
        if (percent != null) 'percent': percent,
        'updatedAt': updatedAt.toIso8601String(),
      };

  static ReadingProgress? fromJson(Object? json) {
    if (json is! Map) return null;
    return ReadingProgress(
      position: (json['position'] as num?)?.toInt() ?? 0,
      total: (json['total'] as num?)?.toInt() ?? 0,
      offset: (json['offset'] as num?)?.toDouble() ?? 0,
      textOffset: (json['textOffset'] as num?)?.toInt(),
      percent: (json['percent'] as num?)?.toDouble(),
      updatedAt: DateTime.tryParse(json['updatedAt'] as String? ?? '') ?? DateTime.now(),
    );
  }
}
