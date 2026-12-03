import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/car.dart';
import '../models/client.dart';
import '../models/repair.dart';
import '../models/repair_part.dart';
import '../models/repair_work.dart';
import '../providers/garage_provider.dart';
import 'new_car_screen.dart';

class NewRepairScreen extends StatefulWidget {
  const NewRepairScreen({super.key});

  @override
  State<NewRepairScreen> createState() => _NewRepairScreenState();
}

class _NewRepairScreenState extends State<NewRepairScreen> {
  final _formKey = GlobalKey<FormState>();
  final _clientSearch = TextEditingController();
  final _clientFocus = FocusNode();
  final _mileageController = TextEditingController();

  DateTime _date = DateTime.now();
  Client? _selectedClient;
  List<Car> _clientCars = [];
  Car? _selectedCar;
  final List<_WorkLine> _works = [_WorkLine()];
  final List<_PartLine> _parts = [_PartLine()];
  bool _saving = false;

  @override
  void dispose() {
    _clientSearch.dispose();
    _clientFocus.dispose();
    _mileageController.dispose();
    for (final w in _works) {
      w.dispose();
    }
    for (final p in _parts) {
      p.dispose();
    }
    super.dispose();
  }

  double get _totalEarned {
    final worksSum = _works.fold<double>(0, (s, w) => s + w.price);
    final partsMargin = _parts.fold<double>(
      0,
      (s, p) => s + (p.clientPrice - p.purchasePrice),
    );
    return worksSum + partsMargin;
  }

  void _onLineChanged() => setState(() {});

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime.now().add(const Duration(days: 365)),
      helpText: 'Дата ремонта',
      cancelText: 'Отмена',
      confirmText: 'Выбрать',
    );
    if (picked != null) {
      setState(() => _date = picked);
    }
  }

  void _addWork() => setState(() => _works.add(_WorkLine()));

  void _removeWork(int index) {
    if (_works.length <= 1) {
      _works[0]
        ..description.clear()
        ..priceController.clear();
      _onLineChanged();
      return;
    }
    setState(() => _works.removeAt(index).dispose());
  }

  void _addPart() => setState(() => _parts.add(_PartLine()));

  void _removePart(int index) {
    if (_parts.length <= 1) {
      _parts[0]
        ..name.clear()
        ..article.clear()
        ..purchaseController.clear()
        ..clientController.clear();
      _onLineChanged();
      return;
    }
    setState(() => _parts.removeAt(index).dispose());
  }

  Future<void> _onClientSelected(Client client) async {
    // Mark the client as selected before the database lookup. On a phone the
    // user can press Save immediately after tapping an autocomplete option;
    // waiting for the cars query here used to leave the field invalid during
    // that short window.
    setState(() {
      _selectedClient = client;
      _clientSearch.text = client.name;
      _clientCars = [];
      _selectedCar = null;
    });

    final cars = await context.read<GarageProvider>().repo.getCarsByClientId(
      client.id!,
    );
    if (!mounted) return;
    if (_selectedClient?.id != client.id) return;
    setState(() {
      _clientCars = cars;
      _selectedCar = cars.length == 1 ? cars.first : null;
    });
  }

  /// Resolves text entered in the field when the autocomplete option was not
  /// activated (this can happen with a mobile keyboard or a fast tap).
  /// Automatic selection is intentionally limited to an exact match or one
  /// unambiguous result, so an arbitrary partial name can never select the
  /// wrong client.
  Future<bool> _trySelectClientFromSearch() async {
    if (_selectedClient != null) return true;

    final query = _clientSearch.text.trim();
    if (query.isEmpty) return false;

    final matches = await context.read<GarageProvider>().repo.searchClients(
      query,
    );
    if (!mounted || matches.isEmpty) return false;

    final normalizedQuery = _normalizeClientText(query);
    Client? exactMatch;
    for (final client in matches) {
      if (_normalizeClientText(client.name) == normalizedQuery ||
          _normalizePhone(client.phone) == _normalizePhone(query)) {
        exactMatch = client;
        break;
      }
    }

    final client = exactMatch ?? (matches.length == 1 ? matches.first : null);
    if (client == null) return false;

    await _onClientSelected(client);
    return mounted && _selectedClient?.id == client.id;
  }

  static String _normalizeClientText(String value) =>
      value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  static String _normalizePhone(String? value) =>
      (value ?? '').replaceAll(RegExp(r'\D'), '');

  Future<void> _openAddCar() async {
    if (_selectedClient == null) return;
    final added = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => NewCarScreen(preselectedClientId: _selectedClient!.id),
      ),
    );
    if (added == true && mounted) {
      await _onClientSelected(_selectedClient!);
    }
  }

  Future<void> _save() async {
    // A typed exact client name/phone is a valid selection even if the
    // autocomplete popup did not deliver its callback on the device.
    await _trySelectClientFromSearch();
    if (!mounted) return;
    if (!_formKey.currentState!.validate()) return;
    if (_selectedCar?.id == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Выберите автомобиль клиента')),
      );
      return;
    }

    final works = _works
        .where((w) => w.description.text.trim().isNotEmpty)
        .map(
          (w) => RepairWork(
            repairId: 0,
            description: w.description.text.trim(),
            price: w.price,
          ),
        )
        .toList();

    final parts = _parts
        .where((p) => p.name.text.trim().isNotEmpty)
        .map(
          (p) => RepairPart(
            repairId: 0,
            name: p.name.text.trim(),
            articleNumber: p.article.text.trim().isEmpty
                ? null
                : p.article.text.trim(),
            purchasePrice: p.purchasePrice,
            clientPrice: p.clientPrice,
          ),
        )
        .toList();

    setState(() => _saving = true);
    try {
      final mileageText = _mileageController.text.trim();
      await context.read<GarageProvider>().repo.insertRepair(
        Repair(
          carId: _selectedCar!.id!,
          date: _isoDate(_date),
          mileage: mileageText.isEmpty ? null : int.parse(mileageText),
        ),
        works: works,
        parts: parts,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Не удалось сохранить: $e')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Новый ремонт'),
        leading: IconButton(
          icon: const Icon(Icons.close, size: 28),
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
        ),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 140),
          children: [
            Text(
              'Клиент и автомобиль',
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            RawAutocomplete<Client>(
              textEditingController: _clientSearch,
              focusNode: _clientFocus,
              displayStringForOption: (c) => c.name,
              optionsBuilder: (value) async {
                return context.read<GarageProvider>().repo.searchClients(
                  value.text,
                );
              },
              onSelected: _onClientSelected,
              fieldViewBuilder:
                  (context, controller, focusNode, onFieldSubmitted) {
                    return TextFormField(
                      controller: controller,
                      focusNode: focusNode,
                      style: const TextStyle(fontSize: 18),
                      decoration: InputDecoration(
                        labelText: 'Клиент',
                        hintText: 'Имя или телефон',
                        filled: true,
                        prefixIcon: const Icon(Icons.person_search),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      validator: (_) =>
                          _selectedClient == null ? 'Выберите клиента' : null,
                      onFieldSubmitted: (_) {
                        _trySelectClientFromSearch();
                      },
                      onChanged: (_) {
                        if (_selectedClient != null) {
                          setState(() {
                            _selectedClient = null;
                            _clientCars = [];
                            _selectedCar = null;
                          });
                        }
                      },
                    );
                  },
              optionsViewBuilder: (context, onSelected, options) {
                return Align(
                  alignment: Alignment.topLeft,
                  child: Material(
                    elevation: 6,
                    borderRadius: BorderRadius.circular(12),
                    color: scheme.surfaceContainerHigh,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 240),
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: options.length,
                        itemBuilder: (context, index) {
                          final client = options.elementAt(index);
                          return ListTile(
                            leading: const Icon(Icons.person_outline),
                            title: Text(client.name),
                            subtitle: Text(client.phone ?? ''),
                            onTap: () => onSelected(client),
                          );
                        },
                      ),
                    ),
                  ),
                );
              },
            ),
            if (_selectedClient != null) ...[
              const SizedBox(height: 16),
              DropdownButtonFormField<Car>(
                key: ValueKey(_selectedCar?.id ?? 'car_none'),
                initialValue: _selectedCar,
                decoration: InputDecoration(
                  labelText: 'Автомобиль *',
                  filled: true,
                  prefixIcon: const Icon(Icons.directions_car_outlined),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                items: _clientCars
                    .map(
                      (c) => DropdownMenuItem(
                        value: c,
                        child: Text('${c.plateNumber} — ${c.title}'),
                      ),
                    )
                    .toList(),
                onChanged: (c) => setState(() => _selectedCar = c),
                validator: (_) =>
                    _selectedCar == null ? 'Выберите автомобиль' : null,
              ),
              if (_clientCars.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'У клиента нет автомобилей — добавьте машину',
                    style: TextStyle(color: scheme.error),
                  ),
                ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _openAddCar,
                  icon: const Icon(Icons.add),
                  label: const Text('Добавить автомобиль'),
                ),
              ),
            ],
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: _DateField(date: _date, onTap: _pickDate),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _mileageController,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    style: const TextStyle(fontSize: 18),
                    decoration: InputDecoration(
                      labelText: 'Пробег, км',
                      filled: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 28),
            _SectionHeader(
              title: 'Работы',
              actionLabel: 'Добавить',
              onAction: _addWork,
            ),
            const SizedBox(height: 8),
            ...List.generate(_works.length, (index) {
              final line = _works[index];
              return _WorkCard(
                key: ObjectKey(line),
                line: line,
                onChanged: _onLineChanged,
                onRemove: () => _removeWork(index),
              );
            }),
            const SizedBox(height: 24),
            _SectionHeader(
              title: 'Запчасти',
              actionLabel: 'Добавить',
              onAction: _addPart,
            ),
            const SizedBox(height: 8),
            ...List.generate(_parts.length, (index) {
              final line = _parts[index];
              return _PartCard(
                key: ObjectKey(line),
                line: line,
                onChanged: _onLineChanged,
                onRemove: () => _removePart(index),
              );
            }),
          ],
        ),
      ),
      bottomNavigationBar: Material(
        elevation: 8,
        color: scheme.surfaceContainerHigh,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Text(
                      'Заработок',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const Spacer(),
                    Text(
                      _formatMoney(_totalEarned),
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(
                            color: scheme.primary,
                            fontWeight: FontWeight.w800,
                          ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  height: 56,
                  child: FilledButton(
                    onPressed: _saving ? null : _save,
                    child: _saving
                        ? const SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text(
                            'Сохранить',
                            style: TextStyle(fontSize: 18),
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String _isoDate(DateTime d) {
    final mm = d.month.toString().padLeft(2, '0');
    final dd = d.day.toString().padLeft(2, '0');
    return '${d.year}-$mm-$dd';
  }

  static String _formatMoney(double value) {
    final rounded = value.round();
    final text = rounded.toString().replaceAllMapped(
      RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
      (m) => '${m[1]} ',
    );
    return '$text ₽';
  }
}

class _DateField extends StatelessWidget {
  const _DateField({required this.date, required this.onTap});

  final DateTime date;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final label =
        '${date.day.toString().padLeft(2, '0')}.${date.month.toString().padLeft(2, '0')}.${date.year}';

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: 'Дата',
          filled: true,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
          suffixIcon: const Icon(Icons.calendar_today_outlined),
        ),
        child: Text(label, style: const TextStyle(fontSize: 18)),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.title,
    required this.actionLabel,
    required this.onAction,
  });

  final String title;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          title,
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
        const Spacer(),
        FilledButton.tonalIcon(
          onPressed: onAction,
          icon: const Icon(Icons.add, size: 22),
          label: Text(actionLabel),
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 48),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            textStyle: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

class _WorkLine {
  final description = TextEditingController();
  final priceController = TextEditingController();

  double get price =>
      double.tryParse(priceController.text.replaceAll(',', '.')) ?? 0;

  void dispose() {
    description.dispose();
    priceController.dispose();
  }
}

class _PartLine {
  final name = TextEditingController();
  final article = TextEditingController();
  final purchaseController = TextEditingController();
  final clientController = TextEditingController();

  double get purchasePrice =>
      double.tryParse(purchaseController.text.replaceAll(',', '.')) ?? 0;
  double get clientPrice =>
      double.tryParse(clientController.text.replaceAll(',', '.')) ?? 0;

  void dispose() {
    name.dispose();
    article.dispose();
    purchaseController.dispose();
    clientController.dispose();
  }
}

class _WorkCard extends StatelessWidget {
  const _WorkCard({
    super.key,
    required this.line,
    required this.onChanged,
    required this.onRemove,
  });

  final _WorkLine line;
  final VoidCallback onChanged;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  controller: line.description,
                  onChanged: (_) => onChanged(),
                  style: const TextStyle(fontSize: 16),
                  decoration: const InputDecoration(
                    labelText: 'Название работы',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: TextField(
                  controller: line.priceController,
                  onChanged: (_) => onChanged(),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                  ],
                  style: const TextStyle(fontSize: 16),
                  decoration: const InputDecoration(
                    labelText: 'Цена',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Удалить',
                onPressed: onRemove,
                icon: const Icon(Icons.delete_outline, size: 26),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PartCard extends StatelessWidget {
  const _PartCard({
    super.key,
    required this.line,
    required this.onChanged,
    required this.onRemove,
  });

  final _PartLine line;
  final VoidCallback onChanged;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: line.name,
                      onChanged: (_) => onChanged(),
                      style: const TextStyle(fontSize: 16),
                      decoration: const InputDecoration(
                        labelText: 'Название',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Удалить',
                    onPressed: onRemove,
                    icon: const Icon(Icons.delete_outline, size: 26),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: line.article,
                onChanged: (_) => onChanged(),
                style: const TextStyle(fontSize: 16),
                decoration: const InputDecoration(
                  labelText: 'Артикул',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: line.purchaseController,
                      onChanged: (_) => onChanged(),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                      ],
                      style: const TextStyle(fontSize: 16),
                      decoration: const InputDecoration(
                        labelText: 'Закупка',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: line.clientController,
                      onChanged: (_) => onChanged(),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                      ],
                      style: const TextStyle(fontSize: 16),
                      decoration: const InputDecoration(
                        labelText: 'Клиенту',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
