import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/car_summary.dart';
import '../models/client.dart';
import '../providers/garage_provider.dart';
import '../utils/formatters.dart';
import 'car_detail_screen.dart';
import 'new_car_screen.dart';

class ClientDetailScreen extends StatefulWidget {
  const ClientDetailScreen({super.key, required this.clientId});

  final int clientId;

  @override
  State<ClientDetailScreen> createState() => _ClientDetailScreenState();
}

class _ClientDetailScreenState extends State<ClientDetailScreen> {
  Client? _client;
  List<CarSummary> _cars = [];
  bool _loading = true;
  bool _editing = false;
  bool _saving = false;

  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _notes = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _notes.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final repo = context.read<GarageProvider>().repo;
    final client = await repo.getClientById(widget.clientId);
    final cars = await repo.getCarSummariesByClientId(widget.clientId);
    if (!mounted) return;
    setState(() {
      _client = client;
      _cars = cars;
      _loading = false;
    });
  }

  void _startEdit() {
    final c = _client!;
    _name.text = c.name;
    _phone.text = c.phone ?? '';
    _notes.text = c.notes ?? '';
    setState(() => _editing = true);
  }

  Future<void> _saveEdit() async {
    if (!_formKey.currentState!.validate() || _client == null) return;
    setState(() => _saving = true);
    try {
      await context.read<GarageProvider>().repo.updateClient(
            _client!.copyWith(
              name: _name.text.trim(),
              phone: _phone.text.trim().isEmpty ? null : _phone.text.trim(),
              notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
            ),
          );
      if (!mounted) return;
      setState(() => _editing = false);
      await _load();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _callPhone(String phone) async {
    final digits = phone.replaceAll(RegExp(r'[^\d+]'), '');
    final uri = Uri(scheme: 'tel', path: digits);
    if (!await launchUrl(uri)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Не удалось открыть звонок')),
        );
      }
    }
  }

  Future<void> _confirmDeleteClient() async {
    final carCount = _cars.length;
    final repairCount = _cars.fold<int>(0, (s, c) => s + c.repairCount);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Удалить клиента?'),
        content: Text(
          'Будут удалены все автомобили ($carCount) '
          'и все ремонты ($repairCount) этого клиента.',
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
    await context.read<GarageProvider>().repo.deleteClient(widget.clientId);
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  Future<void> _openAddCar() async {
    final added = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => NewCarScreen(preselectedClientId: widget.clientId),
      ),
    );
    if (added == true) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Карточка клиента'),
        actions: [
          if (!_editing && !_loading && _client != null) ...[
            IconButton(
              tooltip: 'Редактировать',
              icon: const Icon(Icons.edit_outlined),
              onPressed: _startEdit,
            ),
            IconButton(
              tooltip: 'Удалить',
              icon: Icon(Icons.delete_outline, color: scheme.error),
              onPressed: _confirmDeleteClient,
            ),
          ],
          if (_editing)
            IconButton(
              icon: const Icon(Icons.close),
              onPressed: _saving ? null : () => setState(() => _editing = false),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _client == null
              ? const Center(child: Text('Клиент не найден'))
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                    children: [
                      if (_editing)
                        _buildEditForm(scheme)
                      else
                        _buildClientHeader(scheme),
                      const SizedBox(height: 24),
                      Row(
                        children: [
                          const Icon(Icons.directions_car_outlined, size: 22),
                          const SizedBox(width: 8),
                          Text(
                            'Автомобили клиента',
                            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      if (_cars.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 24),
                          child: Text(
                            'Автомобилей пока нет',
                            style: TextStyle(color: scheme.onSurfaceVariant),
                          ),
                        )
                      else
                        ..._cars.map((s) => _CarCard(summary: s)),
                      const SizedBox(height: 12),
                      SizedBox(
                        height: 52,
                        child: FilledButton.tonalIcon(
                          onPressed: _openAddCar,
                          icon: const Icon(Icons.add, size: 24),
                          label: const Text(
                            'Добавить автомобиль',
                            style: TextStyle(fontSize: 16),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
    );
  }

  Widget _buildClientHeader(ColorScheme scheme) {
    final c = _client!;
    return Material(
      color: scheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.person, size: 32, color: scheme.primary),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    c.name,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                ),
              ],
            ),
            if (c.phone != null && c.phone!.isNotEmpty) ...[
              const SizedBox(height: 12),
              InkWell(
                onTap: () => _callPhone(c.phone!),
                borderRadius: BorderRadius.circular(10),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Icon(Icons.phone, color: scheme.primary, size: 22),
                      const SizedBox(width: 10),
                      Text(
                        c.phone!,
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              color: scheme.primary,
                              decoration: TextDecoration.underline,
                            ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            if (c.notes != null && c.notes!.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                c.notes!,
                style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildEditForm(ColorScheme scheme) {
    return Material(
      color: scheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Form(
          key: _formKey,
          child: Column(
            children: [
              TextFormField(
                controller: _name,
                decoration: const InputDecoration(
                  labelText: 'Имя *',
                  border: OutlineInputBorder(),
                ),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Обязательно' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'Телефон',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _notes,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Заметки',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: FilledButton(
                  onPressed: _saving ? null : _saveEdit,
                  child: _saving
                      ? const CircularProgressIndicator(strokeWidth: 2)
                      : const Text('Сохранить'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CarCard extends StatelessWidget {
  const _CarCard({required this.summary});

  final CarSummary summary;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final car = summary.car;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () {
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => CarDetailScreen(carId: car.id!),
              ),
            );
          },
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: scheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    car.plateNumber,
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1,
                        ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  '${car.brand} ${car.model}${car.year != null ? ' ${car.year}' : ''}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                if (car.vin != null && car.vin!.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    'VIN: ${car.vin}',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          fontFamily: 'monospace',
                          color: scheme.onSurfaceVariant,
                        ),
                  ),
                ],
                const SizedBox(height: 10),
                Row(
                  children: [
                    Icon(Icons.build_outlined, size: 18, color: scheme.primary),
                    const SizedBox(width: 6),
                    Text('${summary.repairCount} ремонтов'),
                  ],
                ),
                if (summary.lastRepairDate != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Последний: ${formatDate(summary.lastRepairDate!)}'
                    '${summary.lastRepairSummary != null ? ' · ${summary.lastRepairSummary}' : ''}',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
