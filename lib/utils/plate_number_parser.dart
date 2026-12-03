/// Парсер российских госномеров из произвольного OCR-текста.
class PlateNumberParser {
  PlateNumberParser._();

  /// Буквы, допустимые на российских номерах (кириллица).
  static const allowedLetters = 'АВЕКМНОРСТУХ';

  /// Латиница → кириллица (похожие символы, которые часто путает OCR).
  static const _latinToCyrillic = <String, String>{
    'A': 'А',
    'B': 'В',
    'E': 'Е',
    'K': 'К',
    'M': 'М',
    'H': 'Н',
    'O': 'О',
    'P': 'Р',
    'C': 'С',
    'T': 'Т',
    'Y': 'У',
    'X': 'Х',
  };

  /// Находит все уникальные госномера в тексте.
  ///
  /// Форматы:
  /// - `А123БВ` (+ опциональный регион, регион отбрасывается)
  /// - `АВ123ГД` (+ опциональный регион)
  static List<String> extractPlates(String rawText) {
    if (rawText.trim().isEmpty) return const [];

    final normalized = _normalizeForSearch(rawText);
    final found = <String>[];
    final seen = <String>{};

    // 1–2 буквы + 3 цифры + 2 буквы (+ регион 2–3 цифры, отбрасывается)
    final pattern = RegExp(
      '([$allowedLetters]{1,2})(\\d{3})([$allowedLetters]{2})(\\d{2,3})?',
    );

    for (final m in pattern.allMatches(normalized)) {
      final plate = '${m[1]}${m[2]}${m[3]}';
      if (seen.add(plate)) found.add(plate);
    }

    return found;
  }

  /// Нормализует уже найденный/введённый номер: верхний регистр, без пробелов.
  static String normalizePlate(String input) {
    final cleaned = _normalizeForSearch(input);
    final plates = extractPlates(cleaned);
    if (plates.isNotEmpty) return plates.first;
    return cleaned;
  }

  /// Проверка «похож на госномер».
  static bool looksLikePlate(String input) {
    return extractPlates(input).isNotEmpty;
  }

  static String plateSearchKey(String input) =>
      _normalizeForSearch(input.trim());

  static final _desktopPlatePattern = RegExp(
    r'^[\p{L}\p{Nd}]+$',
    unicode: true,
  );

  /// Номер из ручного ввода без ограничений на длину и формат региона.
  static String? desktopPlate(String input) {
    final key = plateSearchKey(input);
    return _desktopPlatePattern.hasMatch(key) ? key : null;
  }

  /// A complete passenger plate with its two- or three-digit region.
  static String? fullPlate(String input) {
    final key = plateSearchKey(input);
    final pattern = RegExp(
      '^[$allowedLetters]{1,2}[0-9]{3}[$allowedLetters]{2}[0-9]{2,3}\$',
    );
    return pattern.hasMatch(key) ? key : null;
  }

  static String? legacyBase(String input) {
    final key = plateSearchKey(input);
    final pattern = RegExp(
      '^([$allowedLetters]{1,2}[0-9]{3}[$allowedLetters]{2})(?:[0-9]{2,3})?\$',
    );
    return pattern.firstMatch(key)?[1];
  }

  static String _normalizeForSearch(String raw) {
    final upper = raw.toUpperCase();
    final buf = StringBuffer();
    for (var i = 0; i < upper.length; i++) {
      final ch = upper[i];
      if (ch == ' ' || ch == '-' || ch == '_' || ch == '·' || ch == '.') {
        continue;
      }
      buf.write(_latinToCyrillic[ch] ?? ch);
    }
    return buf.toString();
  }
}
