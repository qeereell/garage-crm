import 'dart:async';

import 'package:flutter/material.dart';

import '../database/database_helper.dart';
import '../models/car.dart';
import '../models/client.dart';
import '../models/repair.dart';
import '../utils/formatters.dart';
import 'desktop_app.dart';
import 'desktop_history.dart';

class DesktopDirectory extends StatefulWidget {
  const DesktopDirectory({
    super.key,
    required this.database,
    this.clients = false,
    required this.onNewOrder,
  });

  final DatabaseHelper database;
  final bool clients;
  final void Function({Car? car, Client? client}) onNewOrder;

  @override
  State<DesktopDirectory> createState() => _DesktopDirectoryState();
}

typedef _Entry = ({Car? car, Client? client});

class _DesktopDirectoryState extends State<DesktopDirectory> {
  static const _page = 40;
  String _query = '';
  final List<_Entry> _entries = [];
  Timer? _timer;
  int _revision = 0;
  bool _loading = true;
  bool _more = false;
  bool _failed = false;
  _Entry? _selected;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load({bool append = false}) async {
    final revision = ++_revision;
    setState(() {
      _loading = true;
      _failed = false;
      if (!append) _entries.clear();
    });
    try {
      final result = await widget.database.searchDesktop(
        _query,
        limit: _page + 1,
        offset: _entries.length,
      );
      final List<_Entry> rows = widget.clients
          ? result.clients
                .map<_Entry>((client) => (car: null, client: client))
                .toList()
          : result.cars
                .map<_Entry>((item) => (car: item.car, client: null))
                .toList();
      if (!mounted || revision != _revision) return;
      setState(() {
        _entries.addAll(rows.take(_page));
        _more = rows.length > _page;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || revision != _revision) return;
      setState(() {
        _failed = true;
        _loading = false;
      });
    }
  }

  void _search(String next) {
    _timer?.cancel();
    _query = next;
    _revision++;
    setState(() {
      _entries.clear();
      _loading = true;
    });
    _timer = Timer(const Duration(milliseconds: 170), _load);
  }

  @override
  Widget build(BuildContext context) {
    final selected = _selected;
    final car = selected?.car;
    final client = selected?.client;
    if (car != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _back(),
          DesktopPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _heading(
                  '${car.title} · ${car.plateNumber}',
                  () => widget.onNewOrder(car: car),
                ),
                FutureBuilder<Repair?>(
                  future: widget.database.getLastRepair(car.id!),
                  builder: (context, snapshot) {
                    final visit = snapshot.data;
                    if (visit == null) return const SizedBox.shrink();
                    return Text(
                      'Последний визит · ${formatDate(visit.date)}'
                      '${visit.notes?.isNotEmpty == true ? '\nЗаметка · ${visit.notes}' : ''}',
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: DesktopHistory(database: widget.database, carId: car.id),
          ),
        ],
      );
    }
    if (client != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _back(),
          DesktopPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _heading(client.name, () => widget.onNewOrder(client: client)),
                if (client.phone?.isNotEmpty == true) Text(client.phone!),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Машины клиента',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          Expanded(
            child: FutureBuilder<List<Car>>(
              future: widget.database.getCarsByClientId(client.id!),
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return const Center(
                    child: Text('Не удалось загрузить машины клиента'),
                  );
                }
                final cars = snapshot.data ?? [];
                if (cars.isEmpty) {
                  return const Center(child: Text('У клиента пока нет машин'));
                }
                return ListView.separated(
                  itemCount: cars.length,
                  separatorBuilder: (context, index) =>
                      const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final car = cars[index];
                    return ListTile(
                      title: Text(car.plateNumber),
                      subtitle: Text(car.title),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => setState(
                        () => _selected = (car: car, client: client),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextFormField(
          initialValue: _query,
          onChanged: _search,
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search),
            labelText: widget.clients
                ? 'Поиск по имени или телефону'
                : 'Поиск по госномеру, марке или модели',
          ),
        ),
        const SizedBox(height: 12),
        if (_loading) const LinearProgressIndicator(),
        if (_failed)
          TextButton(
            onPressed: _load,
            child: const Text('Не удалось загрузить список. Повторить'),
          ),
        Expanded(
          child: _entries.isEmpty && !_loading && !_failed
              ? const Center(child: Text('Ничего не найдено'))
              : ListView.separated(
                  itemCount: _entries.length + (_more && !_loading ? 1 : 0),
                  separatorBuilder: (context, index) =>
                      const Divider(height: 1),
                  itemBuilder: (context, index) {
                    if (index == _entries.length) {
                      return TextButton(
                        onPressed: () => _load(append: true),
                        child: const Text('Показать ещё'),
                      );
                    }
                    final row = _entries[index];
                    final subtitle = row.client?.phone ?? row.car?.title;
                    return Material(
                      color: Theme.of(context).colorScheme.surface,
                      child: ListTile(
                        title: Text(row.client?.name ?? row.car!.plateNumber),
                        subtitle: subtitle == null ? null : Text(subtitle),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => setState(() => _selected = row),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _back() => Align(
    alignment: Alignment.centerLeft,
    child: TextButton.icon(
      onPressed: () => setState(() {
        final client = _selected?.client;
        _selected = _selected?.car != null && client != null
            ? (car: null, client: client)
            : null;
      }),
      icon: const Icon(Icons.arrow_back),
      label: const Text('Назад к списку'),
    ),
  );

  Widget _heading(String name, VoidCallback action) => Wrap(
    spacing: 16,
    runSpacing: 8,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      Text(name, style: Theme.of(context).textTheme.titleLarge),
      FilledButton.icon(
        onPressed: action,
        icon: const Icon(Icons.add),
        label: const Text('Новый заказ'),
      ),
    ],
  );
}
