/// Умный поиск с учётом русского написания и приоритетом совпадений.
class FuzzySearch {
  FuzzySearch._();

  static String normalize(String input) {
    return input.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  }

  /// Сортирует кандидаты: точное → начинается с → содержит.
  /// [haystacks] — строки для сравнения (имя + алиасы).
  static List<T> rank<T>({
    required String query,
    required List<T> items,
    required List<String> Function(T item) fields,
    bool matchSubstring = true,
  }) {
    final q = normalize(query);
    if (q.isEmpty) return List<T>.from(items);

    final exact = <T>[];
    final starts = <T>[];
    final contains = <T>[];

    for (final item in items) {
      final values = fields(item).map(normalize).toList();
      if (values.any((v) => v == q)) {
        exact.add(item);
      } else if (values.any((v) => v.startsWith(q))) {
        starts.add(item);
      } else if (matchSubstring && values.any((v) => v.contains(q))) {
        contains.add(item);
      }
    }

    return [...exact, ...starts, ...contains];
  }
}
