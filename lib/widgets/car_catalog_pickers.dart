import 'package:flutter/material.dart';

import '../models/car_catalog.dart';
import '../services/car_database_service.dart';

/// Кнопка-поле выбора марки/модели с выпадающей стрелкой.
class CatalogSelectField extends StatelessWidget {
  const CatalogSelectField({
    super.key,
    required this.label,
    required this.value,
    required this.enabled,
    required this.onTap,
    this.errorText,
  });

  final String label;
  final String value;
  final bool enabled;
  final VoidCallback? onTap;
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hasValue = value.trim().isNotEmpty;

    return Material(
      color: enabled
          ? scheme.surfaceContainerHighest
          : scheme.surfaceContainerHighest.withValues(alpha: 0.45),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: enabled ? onTap : null,
        child: InputDecorator(
          isEmpty: !hasValue,
          decoration: InputDecoration(
            labelText: label,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            suffixIcon: Icon(
              Icons.arrow_drop_down,
              color: enabled
                  ? scheme.onSurfaceVariant
                  : scheme.onSurface.withValues(alpha: 0.3),
            ),
            errorText: errorText,
          ),
          child: Text(
            hasValue ? value : 'Выберите',
            style: TextStyle(
              fontSize: 16,
              fontWeight: hasValue ? FontWeight.w600 : FontWeight.w400,
              color: hasValue ? scheme.onSurface : scheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}

Future<BrandPickResult?> showBrandPicker(BuildContext context) {
  return showModalBottomSheet<BrandPickResult>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => const _BrandPickerSheet(),
  );
}

class BrandPickResult {
  const BrandPickResult({required this.brand, this.model});

  final CarCatalogBrand brand;
  final CarCatalogModel? model;
}

Future<CarCatalogModel?> showModelPicker(
  BuildContext context, {
  required CarCatalogBrand brand,
}) {
  return showModalBottomSheet<CarCatalogModel>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => _ModelPickerSheet(brand: brand),
  );
}

Future<String?> showManualEntryDialog(
  BuildContext context, {
  required String title,
  String? initial,
}) {
  final controller = TextEditingController(text: initial ?? '');
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: controller,
        autofocus: true,
        textCapitalization: TextCapitalization.words,
        decoration: const InputDecoration(
          border: OutlineInputBorder(),
        ),
        onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Отмена'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, controller.text.trim()),
          child: const Text('ОК'),
        ),
      ],
    ),
  );
}

class _BrandPickerSheet extends StatefulWidget {
  const _BrandPickerSheet();

  @override
  State<_BrandPickerSheet> createState() => _BrandPickerSheetState();
}

class _BrandPickerSheetState extends State<_BrandPickerSheet> {
  final _search = TextEditingController();
  final _focus = FocusNode();
  List<CarCatalogBrand> _results = [];
  List<CarCatalogBrand> _recent = [];
  List<(CarCatalogBrand, CarCatalogModel)> _popular = [];

  @override
  void initState() {
    super.initState();
    _results = CarDatabaseService.instance.brands;
    _search.addListener(_onQuery);
    _loadExtras();
    WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
  }

  Future<void> _loadExtras() async {
    final recent = await CarDatabaseService.instance.getRecentBrands();
    final popular = await CarDatabaseService.instance.getPopularCombos();
    if (!mounted) return;
    setState(() {
      _recent = recent;
      _popular = popular;
    });
  }

  void _onQuery() {
    setState(() {
      _results = CarDatabaseService.instance.searchBrands(_search.text);
    });
  }

  @override
  void dispose() {
    _search.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height * 0.85;
    final queryEmpty = _search.text.trim().isEmpty;

    return SizedBox(
      height: height,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              controller: _search,
              focusNode: _focus,
              decoration: InputDecoration(
                hintText: 'Поиск марки...',
                prefixIcon: const Icon(Icons.search),
                filled: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                suffixIcon: _search.text.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => _search.clear(),
                      ),
              ),
            ),
          ),
          Expanded(
            child: ListView(
              children: [
                if (queryEmpty && _popular.isNotEmpty) ...[
                  _SectionTitle('Часто используемые'),
                  for (final (brand, model) in _popular)
                    ListTile(
                      leading: Text(brand.flagEmoji, style: const TextStyle(fontSize: 22)),
                      title: Text('${brand.name} ${model.name}'),
                      subtitle: Text(model.years),
                      onTap: () async {
                        await CarDatabaseService.instance.rememberBrand(brand);
                        if (context.mounted) {
                          Navigator.pop(
                            context,
                            BrandPickResult(brand: brand, model: model),
                          );
                        }
                      },
                    ),
                ],
                if (queryEmpty && _recent.isNotEmpty) ...[
                  _SectionTitle('Недавние'),
                  for (final brand in _recent)
                    ListTile(
                      leading: Text(brand.flagEmoji, style: const TextStyle(fontSize: 22)),
                      title: Text(brand.name),
                      subtitle: Text(brand.country),
                      onTap: () async {
                        await CarDatabaseService.instance.rememberBrand(brand);
                        if (context.mounted) {
                          Navigator.pop(context, BrandPickResult(brand: brand));
                        }
                      },
                    ),
                ],
                _SectionTitle(queryEmpty ? 'Все марки' : 'Результаты'),
                if (_results.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: Text('Ничего не найдено')),
                  )
                else
                  for (final brand in _results)
                    ListTile(
                      leading: Text(brand.flagEmoji, style: const TextStyle(fontSize: 22)),
                      title: Text(brand.name),
                      subtitle: Text(brand.country),
                      onTap: () async {
                        await CarDatabaseService.instance.rememberBrand(brand);
                        if (context.mounted) {
                          Navigator.pop(context, BrandPickResult(brand: brand));
                        }
                      },
                    ),
              ],
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Отмена'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.tonal(
                      onPressed: () async {
                        final manual = await showManualEntryDialog(
                          context,
                          title: 'Ввести марку вручную',
                        );
                        if (manual == null || manual.isEmpty) return;
                        if (!context.mounted) return;
                        Navigator.pop(
                          context,
                          BrandPickResult(
                            brand: CarCatalogBrand(
                              id: 'manual_${manual.toLowerCase()}',
                              name: manual,
                              country: '',
                              aliases: const [],
                              models: const [],
                            ),
                          ),
                        );
                      },
                      child: const Text('Ввести вручную'),
                    ),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(height: MediaQuery.viewInsetsOf(context).bottom),
        ],
      ),
    );
  }
}

class _ModelPickerSheet extends StatefulWidget {
  const _ModelPickerSheet({required this.brand});

  final CarCatalogBrand brand;

  @override
  State<_ModelPickerSheet> createState() => _ModelPickerSheetState();
}

class _ModelPickerSheetState extends State<_ModelPickerSheet> {
  final _search = TextEditingController();
  final _focus = FocusNode();
  late List<CarCatalogModel> _results;

  @override
  void initState() {
    super.initState();
    _results = widget.brand.models;
    _search.addListener(() {
      setState(() {
        _results = CarDatabaseService.instance.searchModels(
          widget.brand.name,
          _search.text,
        );
      });
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
  }

  @override
  void dispose() {
    _search.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height * 0.85;

    return SizedBox(
      height: height,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Модели ${widget.brand.name}',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              controller: _search,
              focusNode: _focus,
              decoration: InputDecoration(
                hintText: 'Поиск модели...',
                prefixIcon: const Icon(Icons.search),
                filled: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
          ),
          Expanded(
            child: _results.isEmpty
                ? const Center(child: Text('Ничего не найдено'))
                : ListView.builder(
                    itemCount: _results.length,
                    itemBuilder: (context, i) {
                      final model = _results[i];
                      return ListTile(
                        title: Text(model.name),
                        subtitle: Text('${model.years} • ${model.body}'),
                        onTap: () => Navigator.pop(context, model),
                      );
                    },
                  ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Отмена'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.tonal(
                      onPressed: () async {
                        final manual = await showManualEntryDialog(
                          context,
                          title: 'Ввести модель вручную',
                        );
                        if (manual == null || manual.isEmpty) return;
                        if (!context.mounted) return;
                        Navigator.pop(
                          context,
                          CarCatalogModel(
                            name: manual,
                            years: '',
                            body: '',
                          ),
                        );
                      },
                      child: const Text('Ввести вручную'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Text(
        text,
        style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w700,
            ),
      ),
    );
  }
}
