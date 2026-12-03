class CarCatalogModel {
  final String name;
  final String years;
  final String body;
  final List<String> aliases;

  const CarCatalogModel({
    required this.name,
    required this.years,
    required this.body,
    this.aliases = const [],
  });

  factory CarCatalogModel.fromJson(Map<String, dynamic> json) {
    return CarCatalogModel(
      name: json['name'] as String,
      years: json['years'] as String? ?? '',
      body: json['body'] as String? ?? '',
      aliases: (json['aliases'] as List<dynamic>? ?? const []).cast<String>(),
    );
  }

  /// Годы выпуска: от..до (включительно). «наст.время» → текущий год.
  (int, int)? get yearRange {
    final match = RegExp(
      r'(\d{4})\s*[-–—]\s*(.+)',
      unicode: true,
    ).firstMatch(years);
    if (match == null) return null;
    final from = int.tryParse(match[1]!);
    if (from == null) return null;
    final endRaw = match[2]!.trim().toLowerCase();
    final to = endRaw.contains('наст')
        ? DateTime.now().year
        : int.tryParse(RegExp(r'\d{4}').firstMatch(endRaw)?.group(0) ?? '');
    if (to == null) return null;
    return (from, to);
  }

  List<int> get suggestedYears {
    final range = yearRange;
    if (range == null) return const [];
    final (from, to) = range;
    if (to < from) return const [];
    return [for (var y = to; y >= from; y--) y];
  }
}

class CarCatalogBrand {
  final String id;
  final String name;
  final String country;
  final List<String> aliases;
  final List<CarCatalogModel> models;

  const CarCatalogBrand({
    required this.id,
    required this.name,
    required this.country,
    required this.aliases,
    required this.models,
  });

  factory CarCatalogBrand.fromJson(Map<String, dynamic> json) {
    final modelsJson = json['models'] as List<dynamic>? ?? const [];
    final aliasesJson = json['aliases'] as List<dynamic>? ?? const [];
    return CarCatalogBrand(
      id: json['id'] as String? ?? (json['name'] as String).toLowerCase(),
      name: json['name'] as String,
      country: json['country'] as String? ?? '',
      aliases: aliasesJson.map((e) => e.toString()).toList(),
      models: modelsJson
          .map((e) => CarCatalogModel.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }

  String get flagEmoji {
    switch (country) {
      case 'Россия':
        return '🇷🇺';
      case 'Япония':
        return '🇯🇵';
      case 'Корея':
        return '🇰🇷';
      case 'Германия':
        return '🇩🇪';
      case 'Китай':
        return '🇨🇳';
      case 'США':
        return '🇺🇸';
      case 'Франция':
        return '🇫🇷';
      case 'Чехия':
        return '🇨🇿';
      case 'Швеция':
        return '🇸🇪';
      case 'Великобритания':
        return '🇬🇧';
      default:
        return '🚗';
    }
  }
}
