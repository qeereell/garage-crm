import 'dart:async';

import 'package:flutter/material.dart';

import '../database/database_helper.dart';
import '../models/repair.dart';
import '../models/repair_list_item.dart';
import '../utils/formatters.dart';
import 'desktop_fields.dart';
import 'repair_editor.dart';

class DesktopHistory extends StatefulWidget {
  const DesktopHistory({
    super.key,
    required this.database,
    this.savedRepair,
    this.carId,
    this.day,
    this.onEdit,
    this.selectedRowKey,
    this.onLoaded,
  });

  final DatabaseHelper database;
  final int? savedRepair;
  final int? carId;
  final DateTime? day;
  final VoidCallback? onEdit;
  final Key? selectedRowKey;
  final VoidCallback? onLoaded;

  @override
  State<DesktopHistory> createState() => _DesktopHistoryState();
}

class _DesktopHistoryState extends State<DesktopHistory> {
  static const _pageSize = 40;
  String _query = '';
  RepairListItem? _pinned;
  int _revision = 0;
  List<RepairListItem> _items = [];
  Timer? _timer;
  bool _loading = true;
  bool _hasMore = false;
  String? _error;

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

  Future<void> _load({bool append = false, bool refresh = false}) async {
    final revision = ++_revision;
    final size = refresh && _items.length > _pageSize
        ? _items.length
        : _pageSize;
    setState(() {
      _loading = true;
      _error = null;
      if (!append && !refresh) _items = [];
    });
    try {
      final rows = await widget.database.getRecentRepairs(
        query: _query,
        limit: size + 1,
        offset: append ? _items.length : 0,
        carId: widget.carId,
        fromDate: widget.day == null ? null : orderDate(widget.day!),
        beforeDate: widget.day == null
            ? null
            : orderDate(
                DateTime(
                  widget.day!.year,
                  widget.day!.month,
                  widget.day!.day + 1,
                ),
              ),
      );
      if (!mounted || revision != _revision) return;
      final saved = widget.savedRepair;
      RepairListItem? pinned;
      if (!append &&
          saved != null &&
          _query.trim().isEmpty &&
          !rows.take(2).any((row) => row.id == saved)) {
        pinned =
            rows.where((row) => row.id == saved).firstOrNull ??
            (await widget.database.getRecentRepairs(
              repairId: saved,
              limit: 1,
            )).firstOrNull;
      }
      if (!mounted || revision != _revision) return;
      setState(() {
        if (!append) {
          _items = [];
          _pinned = pinned;
        }
        _items.addAll(rows.take(size));
        _hasMore = rows.length > size;
        _loading = false;
      });
      widget.onLoaded?.call();
    } catch (_) {
      if (!mounted || revision != _revision) return;
      setState(() {
        _error = 'Не удалось прочитать историю.';
        _loading = false;
      });
    }
  }

  void _search(String value) {
    _query = value;
    _timer?.cancel();
    _revision++;
    setState(() {
      _loading = true;
      _items = [];
      _pinned = null;
    });
    _timer = Timer(const Duration(milliseconds: 170), _load);
  }

  void _open(RepairListItem row) {
    showDialog<void>(
      context: context,
      builder: (context) => _RepairDetailsDialog(
        database: widget.database,
        repairId: row.id,
        onEdit: () {
          if (!mounted) return;
          unawaited(_load(refresh: true));
          widget.onEdit?.call();
        },
      ),
    );
  }

  Widget _row(RepairListItem row) {
    final selected = row.id == widget.savedRepair;
    final theme = Theme.of(context);
    return Material(
      color: selected
          ? theme.colorScheme.surfaceContainerHighest
          : theme.colorScheme.surface,
      child: ListTile(
        key: selected && widget.selectedRowKey != null
            ? widget.selectedRowKey
            : ValueKey(row.id),
        title: Text('${row.plateNumber} · ${row.carTitle}'),
        subtitle: Text(
          '${formatDate(row.date)} · ${row.worksSummary}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: Text(
          orderMoney(row.workTotal),
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
            color: theme.colorScheme.primary,
          ),
        ),
        onTap: () => _open(row),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pinned = _pinned;
    final visible = pinned == null
        ? _items
        : _items.where((row) => row.id != pinned.id).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.day == null)
          TextFormField(
            initialValue: _query,
            onChanged: _search,
            decoration: const InputDecoration(
              labelText: 'Поиск по госномеру',
              prefixIcon: Icon(Icons.search),
            ),
          ),
        const SizedBox(height: 12),
        if (_loading) const LinearProgressIndicator(),
        if (_error != null)
          TextButton(onPressed: _load, child: Text('$_error Повторить')),
        if (pinned != null) ...[
          const Text('Только что сохранён'),
          _row(pinned),
          const SizedBox(height: 12),
        ],
        Expanded(
          child: _items.isEmpty && !_loading && _error == null
              ? const Center(child: Text('Заказы не найдены'))
              : ListView.separated(
                  itemCount: visible.length + (_hasMore && !_loading ? 1 : 0),
                  separatorBuilder: (context, index) =>
                      const Divider(height: 1),
                  itemBuilder: (context, index) {
                    if (index == visible.length) {
                      return TextButton(
                        onPressed: () => _load(append: true),
                        child: const Text('Показать ещё'),
                      );
                    }
                    return _row(visible[index]);
                  },
                ),
        ),
      ],
    );
  }
}

class _RepairDetailsDialog extends StatefulWidget {
  const _RepairDetailsDialog({
    required this.database,
    required this.repairId,
    required this.onEdit,
  });

  final DatabaseHelper database;
  final int repairId;
  final VoidCallback onEdit;

  @override
  State<_RepairDetailsDialog> createState() => _RepairDetailsDialogState();
}

class _RepairDetailsDialogState extends State<_RepairDetailsDialog> {
  late Future<(Repair, String, String?)?> _details = _load();

  void _reload() {
    final next = _load();
    setState(() {
      _details = next;
    });
  }

  Future<(Repair, String, String?)?> _load() async {
    final repair = await widget.database.getRepair(widget.repairId);
    if (repair == null) return null;
    final car = await widget.database.getCar(repair.carId);
    if (car == null) return null;
    final clientId = car.clientId;
    final client = clientId == null
        ? null
        : await widget.database.getClient(clientId);
    return (repair, '${car.plateNumber} · ${car.title}', client?.name);
  }

  Future<void> _edit(Repair repair) async {
    final changed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) =>
          RepairEditor(database: widget.database, repair: repair),
    );
    if (changed == true && mounted) {
      _reload();
      widget.onEdit();
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _details,
    builder: (context, snapshot) {
      final loading = snapshot.connectionState != ConnectionState.done;
      final details = loading ? null : snapshot.data;
      return AlertDialog(
        title: Text(details?.$2 ?? 'Детали заказа'),
        scrollable: true,
        content: SizedBox(
          width: 440,
          child: loading
              ? const LinearProgressIndicator()
              : snapshot.hasError
              ? TextButton(
                  onPressed: _reload,
                  child: const Text('Не удалось открыть заказ. Повторить'),
                )
              : details == null
              ? const Text('Заказ не найден')
              : _content(details.$1, details.$3),
        ),
        actions: [
          if (details != null)
            TextButton(
              onPressed: () => _edit(details.$1),
              child: const Text('Редактировать заказ'),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Закрыть'),
          ),
        ],
      );
    },
  );

  Widget _content(Repair repair, String? client) {
    final worksCost = repair.works.fold<double>(
      0,
      (sum, work) => sum + work.price,
    );
    final partsCost = repair.parts.fold<double>(
      0,
      (sum, part) => sum + part.clientPrice,
    );
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(formatDate(repair.date)),
        if (client != null) Text('Клиент · $client'),
        if (repair.mileage != null) Text('Пробег · ${repair.mileage} км'),
        const Divider(height: 24),
        if (repair.works.isNotEmpty)
          Text('Работы', style: theme.textTheme.titleSmall),
        for (final work in repair.works)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(work.description),
            trailing: repair.works.length > 1 || repair.parts.isNotEmpty
                ? Text(orderMoney(work.price))
                : null,
          ),
        if (repair.parts.isNotEmpty) ...[
          Text('Запчасти', style: theme.textTheme.titleSmall),
          for (final part in repair.parts)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(part.name),
              subtitle: part.articleNumber == null
                  ? null
                  : Text(part.articleNumber!),
              trailing: Text(orderMoney(part.clientPrice)),
            ),
        ],
        const Divider(height: 24),
        Text(
          'Получено · ${orderMoney(worksCost + partsCost)}',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
            color: theme.colorScheme.primary,
          ),
        ),
        if (repair.notes?.isNotEmpty ?? false) ...[
          const SizedBox(height: 12),
          Text('Заметка · ${repair.notes}'),
        ],
      ],
    );
  }
}
