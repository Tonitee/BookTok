/// ISBN-10 ou 13 (com hífens, espaços, "urn:isbn:") → ISBN-13 válido, ou null.
String? toIsbn13(String? value) {
  if (value == null) return null;
  final s = value.toUpperCase().replaceAll(RegExp(r'[^0-9X]'), '');
  if (s.length == 13 && RegExp(r'^97[89]\d{10}$').hasMatch(s)) {
    return _check13(s.substring(0, 12)) == s[12] ? s : null;
  }
  if (s.length == 10 && RegExp(r'^\d{9}[\dX]$').hasMatch(s)) {
    var sum = 0;
    for (var i = 0; i < 9; i++) {
      sum += int.parse(s[i]) * (10 - i);
    }
    sum += s[9] == 'X' ? 10 : int.parse(s[9]);
    if (sum % 11 != 0) return null;
    final body = '978${s.substring(0, 9)}';
    return '$body${_check13(body)}';
  }
  return null;
}

String _check13(String first12) {
  var sum = 0;
  for (var i = 0; i < 12; i++) {
    sum += int.parse(first12[i]) * (i.isEven ? 1 : 3);
  }
  return '${(10 - sum % 10) % 10}';
}

final _isbnInText = RegExp(
  r'ISBN(?:-1[03])?\s*(?:\(?[a-zA-Z\s.\-]*\)?)?[:\s]*((?:97[89][\s\-]?)?\d[\d\s\-]{7,15}[\dXx])',
);

/// Procura ISBNs num texto (página de créditos, ficha catalográfica). Só os válidos, sem repetir.
List<String> findIsbns(String text, {int max = 4}) {
  final found = <String>{};
  for (final m in _isbnInText.allMatches(text)) {
    final isbn = toIsbn13(m.group(1));
    if (isbn != null) found.add(isbn);
    if (found.length >= max) break;
  }
  return found.toList();
}
