import 'package:flutter/material.dart';

import '../database/database_helper.dart';
import '../utils/formatters.dart';
import 'desktop_app.dart';
import 'desktop_fields.dart';
import 'desktop_history.dart';

class DesktopCalendar extends StatefulWidget {
  const DesktopCalendar({super.key, required this.database});

  final DatabaseHelper database;

  @override
  State<DesktopCalendar> createState() => _DesktopCalendarState();
}

class _DesktopCalendarState extends State<DesktopCalendar> {
  static const _months = [
    'Январь',
    'Февраль',
    'Март',
    'Апрель',
    'Май',
    'Июнь',
    'Июль',
    'Август',
    'Сентябрь',
    'Октябрь',
    'Ноябрь',
    'Декабрь',
  ];
  static const _week = ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс'];

  late DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  DateTime? _day;
  late Future<Map<String, double>> _totals = _load();

  Future<Map<String, double>> _load() {
    final start = orderDate(_month);
    final end = orderDate(DateTime(_month.year, _month.month + 1));
    return widget.database.orderTotalsByDate(start, end);
  }

  void _move(int delta) => setState(() {
    _month = DateTime(_month.year, _month.month + delta);
    _totals = _load();
  });

  void _closeDay() => setState(() {
    _day = null;
    _totals = _load();
  });

  @override
  Widget build(BuildContext context) {
    final day = _day;
    if (day != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 16,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              TextButton.icon(
                onPressed: _closeDay,
                icon: const Icon(Icons.arrow_back),
                label: const Text('К месяцу'),
              ),
              Text(
                formatDate(orderDate(day)),
                style: Theme.of(context).textTheme.titleLarge,
              ),
              FutureBuilder<Map<String, double>>(
                future: _totals,
                builder: (context, snapshot) => snapshot.hasData
                    ? Text(
                        'Получено за день · ${orderMoney(snapshot.data![orderDate(day)] ?? 0)}',
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ),
          Expanded(
            child: DesktopHistory(
              database: widget.database,
              day: day,
              onEdit: () => setState(() {
                _totals = _load();
              }),
            ),
          ),
        ],
      );
    }
    return SingleChildScrollView(
      child: DesktopPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                IconButton(
                  onPressed: () => _move(-1),
                  tooltip: 'Предыдущий месяц',
                  icon: const Icon(Icons.chevron_left),
                ),
                Text(
                  '${_months[_month.month - 1]} ${_month.year}',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                IconButton(
                  onPressed: () => _move(1),
                  tooltip: 'Следующий месяц',
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
            const SizedBox(height: 16),
            FutureBuilder<Map<String, double>>(
              future: _totals,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const LinearProgressIndicator();
                }
                if (snapshot.hasError) {
                  return TextButton(
                    onPressed: () => _move(0),
                    child: const Text('Не удалось загрузить итоги. Повторить'),
                  );
                }
                final totals = snapshot.data!;
                final received = totals.values.fold<double>(
                  0,
                  (sum, day) => sum + day,
                );
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Получено за месяц · ${orderMoney(received)}',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 12),
                    _grid(totals),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _grid(Map<String, double> totals) {
    final start = _month.weekday - 1;
    final count = DateTime(_month.year, _month.month + 1, 0).day;
    final weeks = (start + count + 6) ~/ 7;
    return Table(
      border: TableBorder.all(
        color: Theme.of(context).colorScheme.outlineVariant,
      ),
      children: [
        TableRow(
          children: [
            for (final item in _week)
              Padding(padding: const EdgeInsets.all(8), child: Text(item)),
          ],
        ),
        for (var week = 0; week < weeks; week++)
          TableRow(
            children: [
              for (var weekday = 0; weekday < 7; weekday++)
                _cell(week * 7 + weekday - start + 1, count, totals),
            ],
          ),
      ],
    );
  }

  Widget _cell(int n, int count, Map<String, double> totals) {
    if (n < 1 || n > count) return const SizedBox(height: 86);
    final day = DateTime(_month.year, _month.month, n);
    final sum = totals[orderDate(day)];
    return InkWell(
      onTap: () => setState(() => _day = day),
      child: SizedBox(
        height: 86,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('$n'),
              if (sum != null)
                Flexible(
                  child: Tooltip(
                    message: orderMoney(sum),
                    child: Text(
                      orderMoney(sum),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
