import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/car_catalog.dart';
import '../utils/fuzzy_search.dart';

/// Парсинг JSON каталога в фоновом isolate — не блокирует UI-поток.
List<CarCatalogBrand> _parseCarCatalogJson(String raw) {
  final json = jsonDecode(raw) as Map<String, dynamic>;
  final list = json['brands'] as List<dynamic>;
  return list
      .map((e) => CarCatalogBrand.fromJson(e as Map<String, dynamic>))
      .toList();
}

/// Встроенный каталог марок/моделей + пользовательские записи + история.
class CarDatabaseService {
  CarDatabaseService._();
  static final CarDatabaseService instance = CarDatabaseService._();

  static const _assetPath = 'assets/car_database.json';
  static const _recentBrandsKey = 'car_catalog_recent_brands';
  static const _popularCombosKey = 'car_catalog_popular_combos';
  static const _customCatalogKey = 'car_catalog_custom_brands';
  static const _maxRecent = 10;

  List<CarCatalogBrand> _brands = [];
  bool _loaded = false;

  bool get isLoaded => _loaded;
  List<CarCatalogBrand> get brands => List.unmodifiable(_brands);

  Future<void>? _loading;

  Future<void> load() {
    if (_loaded) return Future.value();
    return _loading ??= _load().whenComplete(() => _loading = null);
  }

  Future<void> _load() async {
    final raw = await rootBundle.loadString(_assetPath);
    // compute уводит jsonDecode/маппинг с main isolate (важно на планшетах).
    _brands = await compute(_parseCarCatalogJson, raw);
    await _mergeCustomBrands();
    _sortBrands();
    _loaded = true;
  }

  Future<void> reloadCustom() async {
    // Перезагрузить только кастомные поверх встроенных — проще полный reload.
    _loaded = false;
    _brands = [];
    await load();
  }

  void _sortBrands() {
    _brands.sort(
      (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
    );
  }

  Future<void> _mergeCustomBrands() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_customCatalogKey);
    if (raw == null || raw.isEmpty) return;
    final list = jsonDecode(raw) as List<dynamic>;
    for (final item in list) {
      final custom = CarCatalogBrand.fromJson(item as Map<String, dynamic>);
      final existing = findBrandById(custom.id) ?? findBrandByName(custom.name);
      if (existing == null) {
        _brands.add(custom);
        continue;
      }
      // Добавить новые модели к существующей марке.
      final known = existing.models
          .map((m) => FuzzySearch.normalize(m.name))
          .toSet();
      final mergedModels = [
        ...existing.models,
        for (final m in custom.models)
          if (!known.contains(FuzzySearch.normalize(m.name))) m,
      ];
      final index = _brands.indexWhere((b) => b.id == existing.id);
      if (index >= 0) {
        _brands[index] = CarCatalogBrand(
          id: existing.id,
          name: existing.name,
          country: existing.country,
          aliases: existing.aliases,
          models: mergedModels,
        );
      }
    }
  }

  /// Сохраняет марку/модель в пользовательский каталог, если их ещё нет.
  Future<CarCatalogBrand> ensureBrandAndModel({
    required String brandName,
    required String modelName,
  }) async {
    final trimmedBrand = brandName.trim();
    final trimmedModel = modelName.trim();
    var brand = findBrandByName(trimmedBrand);

    if (brand == null) {
      brand = CarCatalogBrand(
        id: 'custom_${FuzzySearch.normalize(trimmedBrand).replaceAll(' ', '_')}',
        name: trimmedBrand,
        country: 'Другое',
        aliases: const [],
        models: [CarCatalogModel(name: trimmedModel, years: '', body: '')],
      );
      _brands.add(brand);
      _sortBrands();
      await _persistCustomCatalog();
      await rememberBrand(brand);
      await rememberCombo(brand.id, trimmedModel);
      return brand;
    }

    final hasModel = brand.models.any(
      (m) =>
          FuzzySearch.normalize(m.name) == FuzzySearch.normalize(trimmedModel),
    );
    if (!hasModel) {
      final updated = CarCatalogBrand(
        id: brand.id,
        name: brand.name,
        country: brand.country,
        aliases: brand.aliases,
        models: [
          ...brand.models,
          CarCatalogModel(name: trimmedModel, years: '', body: ''),
        ],
      );
      final index = _brands.indexWhere((b) => b.id == brand!.id);
      if (index >= 0) _brands[index] = updated;
      brand = updated;
      await _persistCustomCatalog();
    }

    await rememberBrand(brand);
    await rememberCombo(brand.id, trimmedModel);
    return brand;
  }

  Future<void> _persistCustomCatalog() async {
    final prefs = await SharedPreferences.getInstance();
    // Сохраняем только кастомные марки и кастомные модели у встроенных.
    final customPayload = <Map<String, dynamic>>[];

    for (final brand in _brands) {
      final isFullyCustom = brand.id.startsWith('custom_');
      if (isFullyCustom) {
        customPayload.add({
          'id': brand.id,
          'name': brand.name,
          'country': brand.country,
          'aliases': brand.aliases,
          'models': [
            for (final m in brand.models)
              {'name': m.name, 'years': m.years, 'body': m.body},
          ],
        });
        continue;
      }

      // Для встроенных — только модели без years (добавленные вручную).
      final customModels = brand.models
          .where((m) => m.years.isEmpty && m.body.isEmpty)
          .toList();
      if (customModels.isEmpty) continue;
      customPayload.add({
        'id': brand.id,
        'name': brand.name,
        'country': brand.country,
        'aliases': const <String>[],
        'models': [
          for (final m in customModels)
            {'name': m.name, 'years': '', 'body': ''},
        ],
      });
    }

    await prefs.setString(_customCatalogKey, jsonEncode(customPayload));
  }

  List<CarCatalogBrand> searchBrands(String query, {bool prefixOnly = false}) {
    return FuzzySearch.rank(
      query: query,
      items: _brands,
      fields: (b) => [b.name, b.id, ...b.aliases],
      matchSubstring: !prefixOnly,
    );
  }

  CarCatalogBrand? findBrandByName(String name) {
    final q = FuzzySearch.normalize(name);
    for (final b in _brands) {
      if (FuzzySearch.normalize(b.name) == q) return b;
      if (b.aliases.any((a) => FuzzySearch.normalize(a) == q)) return b;
    }
    return null;
  }

  CarCatalogBrand? findBrandById(String id) {
    for (final b in _brands) {
      if (b.id == id) return b;
    }
    return null;
  }

  List<CarCatalogModel> getModelsForBrand(String brandName) {
    final brand = findBrandByName(brandName);
    return brand?.models ?? const [];
  }

  List<CarCatalogModel> searchModels(String brandName, String query) {
    final models = getModelsForBrand(brandName);
    return FuzzySearch.rank(
      query: query,
      items: models,
      fields: (m) => [m.name, ...m.aliases],
    );
  }

  List<({String brand, String model})> searchModelPairs(String query) {
    final normalized = FuzzySearch.normalize(query);
    if (normalized.length < 2) return const [];
    final candidates = [
      for (final brand in _brands)
        for (final model in brand.models) (brand: brand, model: model),
    ];
    final matches = FuzzySearch.rank(
      query: normalized,
      items: candidates,
      fields: (candidate) {
        final names = [candidate.model.name, ...candidate.model.aliases];
        return [
          ...names,
          for (final alias in [
            candidate.brand.name,
            ...candidate.brand.aliases,
          ])
            if (normalized.startsWith('${FuzzySearch.normalize(alias)} '))
              for (final name in names) '$alias $name',
        ];
      },
      matchSubstring: false,
    );
    return [
      for (final match in matches)
        (brand: match.brand.name, model: match.model.name),
    ];
  }

  Future<List<String>> getRecentBrandIds() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getStringList(_recentBrandsKey) ?? const [];
  }

  Future<List<CarCatalogBrand>> getRecentBrands() async {
    final ids = await getRecentBrandIds();
    final result = <CarCatalogBrand>[];
    for (final id in ids) {
      final brand = findBrandById(id);
      if (brand != null) result.add(brand);
    }
    return result;
  }

  Future<void> rememberBrand(CarCatalogBrand brand) async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_recentBrandsKey) ?? <String>[];
    list.remove(brand.id);
    list.insert(0, brand.id);
    while (list.length > _maxRecent) {
      list.removeLast();
    }
    await prefs.setStringList(_recentBrandsKey, list);
  }

  Future<void> rememberCombo(String brandId, String modelName) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_popularCombosKey) ?? <String>[];
    final key = '$brandId|$modelName';
    final counts = <String, int>{};
    for (final entry in raw) {
      final parts = entry.split('::');
      if (parts.length != 2) continue;
      counts[parts[0]] = int.tryParse(parts[1]) ?? 0;
    }
    counts[key] = (counts[key] ?? 0) + 1;
    final sorted = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final stored = sorted.take(20).map((e) => '${e.key}::${e.value}').toList();
    await prefs.setStringList(_popularCombosKey, stored);
  }

  Future<List<(CarCatalogBrand, CarCatalogModel)>> getPopularCombos({
    int limit = 5,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_popularCombosKey) ?? <String>[];
    final result = <(CarCatalogBrand, CarCatalogModel)>[];
    for (final entry in raw) {
      final parts = entry.split('::');
      if (parts.isEmpty) continue;
      final keyParts = parts[0].split('|');
      if (keyParts.length != 2) continue;
      final brand = findBrandById(keyParts[0]);
      if (brand == null) continue;
      CarCatalogModel? model;
      for (final m in brand.models) {
        if (m.name == keyParts[1]) {
          model = m;
          break;
        }
      }
      if (model != null) result.add((brand, model));
      if (result.length >= limit) break;
    }
    return result;
  }
}
