import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../database/database_helper.dart';
import '../models/car.dart';
import '../models/client.dart';
import '../models/repair.dart';
import '../utils/formatters.dart';

class CarDetailScreen extends StatefulWidget {
  const CarDetailScreen({super.key, required this.carId});

  final int carId;

  @override
  State<CarDetailScreen> createState() => _CarDetailScreenState();
}

class _CarDetailScreenState extends State<CarDetailScreen> {
  Car? _car;
  Client? _client;
  List<Repair> _repairs = [];
  bool _loading = true;
  String? _error;
  int? _expandedRepairId;
  bool _editing = false;
  bool _saving = false;

  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _plateController;
  late final TextEditingController _brandController;
  late final TextEditingController _modelController;
  late final TextEditingController _yearController;
  late final TextEditingController _vinController;
  late final TextEditingController _clientNameController;
  late final TextEditingController _clientPhoneController;

  @override
  void initState() {
    super.initState();
    _plateController = TextEditingController();
    _brandController = TextEditingController();
    _modelController = TextEditingController();
    _yearController = TextEditingController();
    _vinController = TextEditingController();
    _clientNameController = TextEditingController();
    _clientPhoneController = TextEditingController();
    _load();
  }

  @override
  void dispose() {
    _plateController.dispose();
    _brandController.dispose();
    _modelController.dispose();
    _yearController.dispose();
    _vinController.dispose();
    _clientNameController.dispose();
    _clientPhoneController.dispose();
    super.dispose();
  }

  void _fillFormFromData() {
    final car = _car!;
    final client = _client;
    _plateController.text = car.plateNumber;
    _brandController.text = car.brand;
    _modelController.text = car.model;
    _yearController.text = car.year?.toString() ?? '';
    _vinController.text = car.vin ?? '';
    _clientNameController.text = client?.name ?? '';
    _clientPhoneController.text = client?.phone ?? '';
  }

  void _startEdit() {
    _fillFormFromData();
    setState(() => _editing = true);
  }

  void _cancelEdit() {
    setState(() => _editing = false);
  }

  Future<void> _saveCar() async {
    if (!_formKey.currentState!.validate() || _car == null) return;

    final plate = _plateController.text.trim().toUpperCase();
    if (plate != _car!.plateNumber) {
      final existing = await DatabaseHelper.instance.getCarByPlate(plate);
      if (existing != null && existing.id != _car!.id) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Авто с таким госномером уже есть')),
        );
        return;
      }
    }

    setState(() => _saving = true);
    try {
      final yearText = _yearController.text.trim();
      final vinText = _vinController.text.trim().toUpperCase();

      final updatedCar = Car(
        id: _car!.id,
        clientId: _car!.clientId,
        plateNumber: plate,
        brand: _brandController.text.trim(),
        model: _modelController.text.trim(),
        brandId: _car!.brandId,
        year: yearText.isEmpty ? null : int.parse(yearText),
        vin: vinText.isEmpty ? null : vinText,
        imagePath: _car!.imagePath,
        createdAt: _car!.createdAt,
      );
      await DatabaseHelper.instance.updateCar(updatedCar);

      if (_client != null) {
        final phoneText = _clientPhoneController.text.trim();
        await DatabaseHelper.instance.updateClient(
          _client!.copyWith(
            name: _clientNameController.text.trim(),
            phone: phoneText.isEmpty ? null : phoneText,
          ),
        );
      }

      if (!mounted) return;
      setState(() => _editing = false);
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Карточка сохранена')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Ошибка сохранения: $e')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _confirmDeleteCar() async {
    if (_car == null) return;

    final repairCount = _repairs.length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Удалить автомобиль?'),
        content: Text(
          'Будут удалены все ремонты ($repairCount) '
          'автомобиля ${_car!.plateNumber}.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    await DatabaseHelper.instance.deleteCar(_car!.id!);
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final car = await DatabaseHelper.instance.getCar(widget.carId);
      if (car == null) {
        throw StateError('Автомобиль не найден');
      }
      final clientId = car.clientId;
      final client = clientId == null
          ? null
          : await DatabaseHelper.instance.getClient(clientId);
      final repairs = await DatabaseHelper.instance.getRepairsByCar(
        car.id!,
        withDetails: true,
      );

      if (!mounted) return;
      setState(() {
        _car = car;
        _client = client;
        _repairs = repairs;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(_editing ? 'Редактирование' : 'Карточка автомобиля'),
        actions: [
          if (!_loading && _error == null && _car != null && !_editing) ...[
            IconButton(
              tooltip: 'Редактировать',
              icon: const Icon(Icons.edit_outlined, size: 26),
              onPressed: _startEdit,
            ),
            IconButton(
              tooltip: 'Удалить автомобиль',
              icon: const Icon(Icons.delete_outline, size: 26),
              onPressed: _confirmDeleteCar,
            ),
          ],
          if (_editing)
            IconButton(
              tooltip: 'Отмена',
              icon: const Icon(Icons.close, size: 26),
              onPressed: _saving ? null : _cancelEdit,
            ),
        ],
      ),
      body: _buildBody(scheme),
    );
  }

  Widget _buildBody(ColorScheme scheme) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_error != null || _car == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline, size: 48, color: scheme.error),
              const SizedBox(height: 12),
              Text(_error ?? 'Нет данных', textAlign: TextAlign.center),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: _load,
                style: FilledButton.styleFrom(minimumSize: const Size(160, 52)),
                child: const Text('Повторить'),
              ),
            ],
          ),
        ),
      );
    }

    final car = _car!;

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          if (_editing)
            _CarEditForm(
              formKey: _formKey,
              plateController: _plateController,
              brandController: _brandController,
              modelController: _modelController,
              yearController: _yearController,
              vinController: _vinController,
              clientNameController: _clientNameController,
              clientPhoneController: _clientPhoneController,
              saving: _saving,
              onSave: _saveCar,
              onCancel: _cancelEdit,
            )
          else
            _CarHeader(car: car, client: _client),
          const SizedBox(height: 24),
          Text(
            'История ремонтов',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
          ),
          const SizedBox(height: 4),
          Text(
            _repairs.isEmpty
                ? 'Ремонтов пока нет'
                : '${_repairs.length} ${_repairWord(_repairs.length)}',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
          ),
          const SizedBox(height: 12),
          if (_repairs.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 32),
              child: Column(
                children: [
                  Icon(
                    Icons.build_circle_outlined,
                    size: 56,
                    color: scheme.onSurfaceVariant,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Для этого авто ещё не было ремонтов',
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            )
          else
            ..._repairs.map((repair) {
              final expanded = _expandedRepairId == repair.id;
              return _RepairExpandable(
                repair: repair,
                expanded: expanded,
                onToggle: () {
                  setState(() {
                    _expandedRepairId = expanded ? null : repair.id;
                  });
                },
              );
            }),
        ],
      ),
    );
  }

  static String _repairWord(int count) {
    final mod10 = count % 10;
    final mod100 = count % 100;
    if (mod10 == 1 && mod100 != 11) return 'ремонт';
    if (mod10 >= 2 && mod10 <= 4 && (mod100 < 12 || mod100 > 14)) {
      return 'ремонта';
    }
    return 'ремонтов';
  }
}

class _CarEditForm extends StatelessWidget {
  const _CarEditForm({
    required this.formKey,
    required this.plateController,
    required this.brandController,
    required this.modelController,
    required this.yearController,
    required this.vinController,
    required this.clientNameController,
    required this.clientPhoneController,
    required this.saving,
    required this.onSave,
    required this.onCancel,
  });

  final GlobalKey<FormState> formKey;
  final TextEditingController plateController;
  final TextEditingController brandController;
  final TextEditingController modelController;
  final TextEditingController yearController;
  final TextEditingController vinController;
  final TextEditingController clientNameController;
  final TextEditingController clientPhoneController;
  final bool saving;
  final VoidCallback onSave;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fieldBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
    );

    return Material(
      color: scheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Form(
          key: formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: plateController,
                textCapitalization: TextCapitalization.characters,
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                decoration: InputDecoration(
                  labelText: 'Госномер *',
                  filled: true,
                  border: fieldBorder,
                ),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Укажите госномер' : null,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: brandController,
                      decoration: InputDecoration(
                        labelText: 'Марка *',
                        filled: true,
                        border: fieldBorder,
                      ),
                      validator: (v) => (v == null || v.trim().isEmpty)
                          ? 'Обязательно'
                          : null,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextFormField(
                      controller: modelController,
                      decoration: InputDecoration(
                        labelText: 'Модель *',
                        filled: true,
                        border: fieldBorder,
                      ),
                      validator: (v) => (v == null || v.trim().isEmpty)
                          ? 'Обязательно'
                          : null,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: yearController,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  labelText: 'Год',
                  filled: true,
                  border: fieldBorder,
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: vinController,
                textCapitalization: TextCapitalization.characters,
                maxLength: 17,
                style: const TextStyle(fontFamily: 'monospace', letterSpacing: 1),
                decoration: InputDecoration(
                  labelText: 'VIN',
                  hintText: '17 символов',
                  filled: true,
                  border: fieldBorder,
                  counterText: '',
                ),
              ),
              const SizedBox(height: 16),
              Divider(color: scheme.outlineVariant),
              const SizedBox(height: 12),
              Text(
                'Клиент',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: clientNameController,
                decoration: InputDecoration(
                  labelText: 'Имя клиента *',
                  filled: true,
                  border: fieldBorder,
                ),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Укажите имя' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: clientPhoneController,
                keyboardType: TextInputType.phone,
                decoration: InputDecoration(
                  labelText: 'Телефон',
                  filled: true,
                  border: fieldBorder,
                ),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: saving ? null : onCancel,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 52),
                        textStyle: const TextStyle(fontSize: 16),
                      ),
                      child: const Text('Отмена'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: FilledButton(
                      onPressed: saving ? null : onSave,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 52),
                        textStyle: const TextStyle(fontSize: 16),
                      ),
                      child: saving
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('Сохранить'),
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

class _CarHeader extends StatelessWidget {
  const _CarHeader({required this.car, this.client});

  final Car car;
  final Client? client;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Material(
      color: scheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (car.imagePath != null && File(car.imagePath!).existsSync()) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: Image.file(
                    File(car.imagePath!),
                    fit: BoxFit.cover,
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: scheme.secondaryContainer,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                car.plateNumber,
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.2,
                      color: scheme.onSecondaryContainer,
                    ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              '${car.brand} ${car.model}',
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            if (car.year != null) ...[
              const SizedBox(height: 4),
              Text(
                '${car.year} г.',
                style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
              ),
            ],
            if (client != null) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Icon(Icons.person_outline, size: 20, color: scheme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      client!.name,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                ],
              ),
              if (client!.phone != null && client!.phone!.isNotEmpty) ...[
                const SizedBox(height: 4),
                Padding(
                  padding: const EdgeInsets.only(left: 28),
                  child: Text(
                    client!.phone!,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                  ),
                ),
              ],
            ],
            const SizedBox(height: 16),
            Divider(color: scheme.outlineVariant),
            const SizedBox(height: 12),
            Text(
              'VIN',
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: Text(
                    (car.vin == null || car.vin!.trim().isEmpty)
                        ? 'Не указан'
                        : car.vin!,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontFamily: 'monospace',
                          letterSpacing: 0.5,
                          color: (car.vin == null || car.vin!.trim().isEmpty)
                              ? scheme.onSurfaceVariant
                              : scheme.onSurface,
                        ),
                  ),
                ),
                if (car.vin != null && car.vin!.trim().isNotEmpty)
                  IconButton(
                    tooltip: 'Копировать VIN',
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: car.vin!));
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('VIN скопирован')),
                        );
                      }
                    },
                    icon: const Icon(Icons.copy, size: 22),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _RepairExpandable extends StatelessWidget {
  const _RepairExpandable({
    required this.repair,
    required this.expanded,
    required this.onToggle,
  });

  final Repair repair;
  final bool expanded;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final mileage = repair.mileage == null
        ? 'Пробег не указан'
        : '${_formatInt(repair.mileage!)} км';

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onToggle,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            formatDate(repair.date),
                            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            mileage,
                            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      formatMoney(repair.totalEarned),
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            color: scheme.primary,
                            fontWeight: FontWeight.w800,
                          ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      expanded ? Icons.expand_less : Icons.expand_more,
                      color: scheme.onSurfaceVariant,
                    ),
                  ],
                ),
                if (expanded) ...[
                  const SizedBox(height: 12),
                  Divider(height: 1, color: scheme.outlineVariant),
                  const SizedBox(height: 12),
                  if (repair.notes != null && repair.notes!.trim().isNotEmpty) ...[
                    Text(
                      repair.notes!,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  Text(
                    'Работы',
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          color: scheme.onSurfaceVariant,
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  const SizedBox(height: 8),
                  if (repair.works.isEmpty)
                    Text(
                      'Нет работ',
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    )
                  else
                    ...repair.works.map(
                      (w) => Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                w.description,
                                style: Theme.of(context).textTheme.bodyLarge,
                              ),
                            ),
                            Text(
                              formatMoney(w.price),
                              style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  const SizedBox(height: 14),
                  Text(
                    'Запчасти',
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          color: scheme.onSurfaceVariant,
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  const SizedBox(height: 8),
                  if (repair.parts.isEmpty)
                    Text(
                      'Нет запчастей',
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    )
                  else
                    ...repair.parts.map(
                      (p) => Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    p.name,
                                    style: Theme.of(context).textTheme.bodyLarge,
                                  ),
                                ),
                                Text(
                                  formatMoney(p.margin),
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodyLarge
                                      ?.copyWith(
                                        fontWeight: FontWeight.w600,
                                        color: scheme.primary,
                                      ),
                                ),
                              ],
                            ),
                            if (p.articleNumber != null &&
                                p.articleNumber!.trim().isNotEmpty)
                              Text(
                                'Арт. ${p.articleNumber}',
                                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                              ),
                            Text(
                              'Клиенту ${formatMoney(p.clientPrice)} · закупка ${formatMoney(p.purchasePrice)}',
                              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String _formatInt(int value) {
    return value.toString().replaceAllMapped(
          RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
          (m) => '${m[1]} ',
        );
  }
}
