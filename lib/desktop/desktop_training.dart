import 'dart:async';
import 'dart:math' as math;
import 'desktop_app.dart';

import 'package:flutter/material.dart';

import '../database/database_helper.dart';
import '../models/car.dart';
import '../models/client.dart';
import '../models/repair.dart';
import '../models/repair_work.dart';
import 'desktop_fields.dart';
import 'desktop_history.dart';
import 'desktop_order.dart';

class DesktopTraining extends StatefulWidget {
  const DesktopTraining({super.key, required this.onExit});
  final VoidCallback onExit;

  @override
  State<DesktopTraining> createState() => _DesktopTrainingState();
}

class _DesktopTrainingState extends State<DesktopTraining> {
  final _db = DatabaseHelper.training();
  late final Future<void> _ready = _seed();
  int _step = 0;
  Car? _car;
  int? _saved;
  final _layer = GlobalKey();
  final _targets = {for (final s in _steps) s.$1: GlobalKey()};
  Rect? _rect;
  static const _steps = [
    (
      'search',
      'Машина или клиент',
      'Введите госномер, марку автомобиля, имя или телефон клиента. На следующем шаге откроется учебная Lada Granta.',
    ),
    (
      'car',
      'Карточка автомобиля',
      'Здесь появятся модель, госномер и клиент. Ниже показаны работы с прошлого визита.',
    ),
    (
      'Текущий пробег, км',
      'Пробег',
      'Введите показание одометра в километрах, например 42000.',
    ),
    (
      'date',
      'Дата выполнения',
      'Сегодняшняя дата уже указана. Для записи более раннего визита выберите день в календаре.',
    ),
    (
      'works',
      'Выполненные работы',
      'Опишите, что сделали с машиной, например «Замена масла».',
    ),
    (
      'Стоимость работ, ₽',
      'Стоимость работ',
      'Введите стоимость работы в рублях. После сохранения сумма попадёт в выручку за выбранный день.',
    ),
    (
      'parts',
      'Запчасти',
      'Если использовали детали, нажмите «Добавить запчасть». Для заказа без деталей оставьте раздел пустым.',
    ),
    (
      'save',
      'Сохранение',
      'После заполнения формы нажмите «Сохранить заказ». Сейчас «Далее» покажет учебный пример в истории.',
    ),
    (
      'history',
      'История заказов',
      'В строке заказа видны машина, дата, работа и стоимость. Во время работы нажмите на строку, чтобы открыть подробности.',
    ),
  ];
  static const _examples = [
    ('УЧ101', 'Lada', 'Granta', 'Анна (учебный клиент)', 'Замена масла'),
    ('УЧ202', 'Toyota', 'Camry', 'Иван (учебный клиент)', 'Замена фильтра'),
  ];

  Future<void> _seed() async {
    final date = orderDate(DateTime.now().subtract(const Duration(days: 1)));
    for (final (plate, brand, model, name, work) in _examples) {
      final id = await _db.saveDesktopOrder(
        requestId: plate,
        car: Car(
          clientId: null,
          plateNumber: plate,
          brand: brand,
          model: model,
        ),
        newClient: Client(name: name, createdAt: date),
        repair: Repair(carId: 0, date: date, mileage: 40000),
        works: [RepairWork(repairId: 0, description: work, price: 1800)],
      );
      if (_car == null) {
        _car = await _db.getCarByPlate(plate);
        _saved = id;
      }
    }
  }

  void _locate() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final target = _targets[_steps[_step].$1]?.currentContext;
      final layer = _layer.currentContext?.findRenderObject() as RenderBox?;
      if (target == null || layer == null) return;
      Scrollable.ensureVisible(target, alignment: 0.48);
      final box = target.findRenderObject() as RenderBox;
      final rect = (box.localToGlobal(Offset.zero, ancestor: layer) & box.size)
          .inflate(4);
      if (rect != _rect) setState(() => _rect = rect);
    });
  }

  @override
  void dispose() {
    unawaited(
      _ready.then<void>((_) {}, onError: (Object _) {}).whenComplete(_db.close),
    );
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<void>(
      future: _ready,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Scaffold(
            body: Center(
              child: TextButton(
                onPressed: widget.onExit,
                child: const Text('Учебные карточки недоступны · Закрыть'),
              ),
            ),
          );
        }
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        return LayoutBuilder(
          builder: (context, constraints) {
            _locate();
            final last = _step == _steps.length - 1;
            final rect = _rect;
            final step = _steps[_step];
            return Stack(
              key: _layer,
              fit: StackFit.expand,
              children: [
                ExcludeFocus(
                  child: ExcludeSemantics(
                    child: AbsorbPointer(
                      child: DesktopFrame(
                        section: last ? 1 : 0,
                        onSelect: (_) {},
                        body: last
                            ? DesktopHistory(
                                database: _db,
                                savedRepair: _saved,
                                selectedRowKey: _targets['history'],
                                onLoaded: _locate,
                              )
                            : DesktopOrder(
                                key: ValueKey(_step > 0),
                                database: _db,
                                trainingTargets: _targets,
                                initialCar: _step == 0 ? null : _car,
                                onTrainingSelection: (_) => _locate(),
                                onSaved: (_) {},
                              ),
                      ),
                    ),
                  ),
                ),
                CustomPaint(painter: _Spotlight(rect)),
                if (rect != null)
                  CustomSingleChildLayout(
                    delegate: _TipPosition(rect),
                    child: Material(
                      elevation: 8,
                      color: Theme.of(context).colorScheme.surface,
                      borderRadius: BorderRadius.circular(10),
                      child: SingleChildScrollView(
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Semantics(
                                liveRegion: true,
                                child: Text(
                                  'Шаг ${_step + 1} из ${_steps.length} · ${step.$2}',
                                  style: Theme.of(
                                    context,
                                  ).textTheme.titleMedium,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(step.$3),
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 8,
                                children: [
                                  FilledButton(
                                    autofocus: true,
                                    onPressed: last
                                        ? widget.onExit
                                        : () => setState(() {
                                            _rect = null;
                                            _step++;
                                          }),
                                    child: Text(last ? 'Завершить' : 'Далее'),
                                  ),
                                  if (_step > 0)
                                    TextButton(
                                      onPressed: () => setState(() {
                                        _rect = null;
                                        _step--;
                                      }),
                                      child: const Text('Назад'),
                                    ),
                                  TextButton(
                                    onPressed: widget.onExit,
                                    child: const Text('Пропустить'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        );
      },
    );
  }
}

class _Spotlight extends CustomPainter {
  const _Spotlight(this.target);
  final Rect? target;
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size);
    if (target != null) {
      path.addRRect(RRect.fromRectAndRadius(target!, const Radius.circular(6)));
    }
    canvas.drawPath(path, Paint()..color = const Color(0xAA000000));
    if (target != null) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(target!, const Radius.circular(6)),
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
  }

  @override
  bool shouldRepaint(_Spotlight old) => old.target != target;
}

class _TipPosition extends SingleChildLayoutDelegate {
  const _TipPosition(this.target);
  final Rect target;
  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final width = math.min(380.0, constraints.maxWidth - 16);
    final room = math.max(target.top, constraints.maxHeight - target.bottom);
    return BoxConstraints.tightFor(
      width: width,
    ).copyWith(maxHeight: math.max(80.0, room - 20));
  }

  @override
  Offset getPositionForChild(Size size, Size child) {
    final x = target.left.clamp(
      8.0,
      math.max(8.0, size.width - child.width - 8),
    );
    final above = target.top - child.height - 10;
    return Offset(
      x.toDouble(),
      above >= 8
          ? above
          : (target.bottom + 10).clamp(
              8.0,
              math.max(8.0, size.height - child.height - 8),
            ).toDouble(),
    );
  }

  @override
  bool shouldRelayout(_TipPosition old) => old.target != target;
}
