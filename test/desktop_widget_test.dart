import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:garage_crm/database/database_helper.dart';
import 'package:garage_crm/desktop/desktop_app.dart';
import 'package:garage_crm/desktop/desktop_appearance.dart';
import 'package:garage_crm/desktop/desktop_fields.dart';
import 'package:garage_crm/desktop/desktop_history.dart';
import 'package:garage_crm/models/car.dart';
import 'package:garage_crm/models/client.dart';
import 'package:garage_crm/models/repair.dart';
import 'package:garage_crm/models/repair_work.dart';
import 'package:garage_crm/services/car_database_service.dart';
import 'package:garage_crm/utils/formatters.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<void> waitFor(WidgetTester tester, Finder finder) async {
  for (var attempt = 0; attempt < 100; attempt++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 15)),
    );
    await tester.pump(const Duration(milliseconds: 20));
    if (finder.evaluate().isNotEmpty) return;
  }
  fail('В интерфейсе отсутствует $finder');
}

Finder field(String label) => find.byWidgetPredicate(
  (widget) => widget is TextField && widget.decoration?.labelText == label,
);

Future<void> enter(WidgetTester tester, String label, String value) async {
  final input = field(label);
  await tester.ensureVisible(input);
  await tester.enterText(input, value);
}

void main() {
  setUpAll(DatabaseHelper.initialize);

  testWidgets('учебный заказ проходит весь путь отдельно от рабочих данных', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final work = DatabaseHelper.training();
    await tester.runAsync(
      () => work.insertCar(
        const Car(
          clientId: null,
          plateNumber: 'ЛИЧНАЯ',
          brand: 'A',
          model: 'B',
        ),
      ),
    );
    await tester.pumpWidget(
      DesktopApp(database: work, preferences: prefs, offerTraining: true),
    );
    await waitFor(tester, find.text('Далее'));
    expect(find.text('Настройки'), findsOneWidget);
    for (var step = 1; step <= 8; step++) {
      expect(find.textContaining('Шаг $step из 9'), findsOneWidget);
      await tester.tap(find.text('Далее'));
      await waitFor(tester, find.textContaining('Шаг ${step + 1} из 9'));
      if (step == 2) {
        await tester.tap(find.text('Назад'));
        await waitFor(tester, find.textContaining('Шаг 2 из 9'));
        tester.view.physicalSize = const Size(680, 560);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Далее'));
        await waitFor(tester, find.textContaining('Шаг 3 из 9'));
      }
    }
    tester.view.physicalSize = const Size(1400, 900);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Завершить'));
    await tester.pumpAndSettle();
    expect(prefs.getBool('desktop_training_seen'), true);
    expect(
      await tester.runAsync(
        () async => (await work.getAllCars()).single.plateNumber,
      ),
      'ЛИЧНАЯ',
    );
    expect(
      await tester.runAsync(() async => (await work.getAllRepairs()).length),
      0,
    );
    await tester.tap(find.text('Настройки'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Пройти обучение'));
    await waitFor(tester, find.text('Далее'));
    expect(find.textContaining('Шаг 1'), findsOneWidget);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Пропустить'));
    await tester.pumpAndSettle();
    expect(find.text('Пройти обучение'), findsOneWidget);
    await tester.runAsync(work.close);
  });

  test('текст и границы полей читаемы во всех цветовых схемах', () {
    double contrast(Color first, Color second) {
      final values = [first.computeLuminance(), second.computeLuminance()]
        ..sort();
      return (values.last + 0.05) / (values.first + 0.05);
    }

    for (final palette in DesktopPalette.values) {
      for (final brightness in Brightness.values) {
        final theme = palette.theme(brightness);
        final colors = theme.colorScheme;
        final backgrounds = [
          theme.scaffoldBackgroundColor,
          theme.inputDecorationTheme.fillColor!,
          colors.surface,
          colors.surfaceContainer,
          colors.surfaceContainerHigh,
          colors.surfaceContainerHighest,
        ];
        final reason = '${palette.name}/${brightness.name}';
        for (final background in backgrounds) {
          expect(
            contrast(colors.onSurface, background),
            greaterThanOrEqualTo(4.5),
            reason: reason,
          );
          expect(
            contrast(colors.onSurfaceVariant, background),
            greaterThanOrEqualTo(4.5),
            reason: reason,
          );
          expect(
            contrast(colors.primary, background),
            greaterThanOrEqualTo(4.5),
            reason: reason,
          );
        }
        expect(
          contrast(colors.onPrimary, colors.primary),
          greaterThanOrEqualTo(4.5),
          reason: reason,
        );
        expect(
          contrast(colors.onSecondaryContainer, colors.secondaryContainer),
          greaterThanOrEqualTo(4.5),
          reason: reason,
        );
        expect(
          contrast(colors.outline, theme.inputDecorationTheme.fillColor!),
          greaterThanOrEqualTo(3),
          reason: reason,
        );
      }
    }
  });

  testWidgets('тема и схема сразу применяются и загружаются при запуске', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(740, 650);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({'desktop_appearance': 42});
    final db = DatabaseHelper.instance;
    final preferences = (await tester.runAsync(() async {
      await db.openForTesting(inMemoryDatabasePath);
      return SharedPreferences.getInstance();
    }))!;
    ColorScheme scheme() =>
        Theme.of(tester.element(find.byType(Scaffold))).colorScheme;
    try {
      await tester.pumpWidget(
        DesktopApp(database: db, preferences: preferences),
      );
      expect(scheme().brightness, Brightness.light);
      expect(
        scheme().primary,
        DesktopPalette.green.theme(Brightness.light).colorScheme.primary,
      );
      await tester.tap(find.text('Настройки'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Тёмная'));
      await tester.pumpAndSettle();
      expect(scheme().brightness, Brightness.dark);
      await tester.tap(find.text('Синяя'));
      await tester.pumpAndSettle();
      expect(
        scheme().primary,
        DesktopPalette.blue.theme(Brightness.dark).colorScheme.primary,
      );
      expect(preferences.getString('desktop_appearance'), 'dark/blue');
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Синяя'))
            .selected,
        isTrue,
      );
      for (final (name, content) in [
        ('Машины', 'Ничего не найдено'),
        ('Клиенты', 'Ничего не найдено'),
        ('Календарь', 'Получено за месяц · 0 ₽'),
        ('История', 'Заказы не найдены'),
      ]) {
        await tester.tap(find.text(name).first);
        await waitFor(tester, find.text(content));
        expect(scheme().brightness, Brightness.dark);
      }

      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(preferences.reload);
      await tester.pumpWidget(
        DesktopApp(database: db, preferences: preferences),
      );
      expect(scheme().brightness, Brightness.dark);
      expect(
        scheme().primary,
        DesktopPalette.blue.theme(Brightness.dark).colorScheme.primary,
      );
      await tester.tap(find.text('Настройки'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Светлая'));
      await tester.pumpAndSettle();
      expect(scheme().brightness, Brightness.light);
      expect(
        scheme().primary,
        DesktopPalette.blue.theme(Brightness.light).colorScheme.primary,
      );
      expect(preferences.getString('desktop_appearance'), 'light/blue');
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(db.close);
    }
  });

  testWidgets('телефон с префиксом и дата из календаря сохраняются в заказе', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = DatabaseHelper.instance;
    await tester.runAsync(() async {
      await db.openForTesting(inMemoryDatabasePath);
      await db.insertCar(
        const Car(
          clientId: null,
          plateNumber: 'А123ВС77',
          brand: 'Lada',
          model: 'Vesta',
        ),
      );
    });
    try {
      await tester.pumpWidget(DesktopApp(database: db));
      await enter(tester, 'Машина или клиент', 'А123ВС77');
      await waitFor(
        tester,
        find.ancestor(
          of: find.text('Добавить клиента'),
          matching: find.byWidgetPredicate(
            (widget) => widget is TextButton && widget.onPressed != null,
          ),
        ),
      );
      await tester.tap(find.text('Добавить клиента'));
      await tester.pump();
      expect(find.text('+7'), findsOneWidget);
      await enter(tester, 'Имя клиента', 'Тестовый клиент');
      await enter(tester, 'Телефон', '9876543210');
      expect(
        tester.widget<TextField>(field('Телефон')).controller!.text,
        '987 654-32-10',
      );
      await enter(tester, 'Телефон', '+7 (987) 654-32-10');
      expect(
        tester.widget<TextField>(field('Телефон')).controller!.text,
        '987 654-32-10',
      );

      final dateField = field('Дата выполнения');
      await tester.ensureVisible(dateField);
      await tester.tap(dateField);
      await tester.pumpAndSettle();
      final dialog = find.byType(DatePickerDialog);
      expect(dialog, findsOneWidget);
      final now = DateTime.now();
      final day = now.day == 10 ? 11 : 10;
      final chosen = DateTime(now.year, now.month, day);
      await tester.tap(
        find.descendant(of: dialog, matching: find.text('$day')),
      );
      await tester.tap(
        find.descendant(of: dialog, matching: find.text('Выбрать')),
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(dateField).controller!.text,
        formatDate(orderDate(chosen)),
      );

      await enter(tester, 'Текущий пробег, км', '200');
      await enter(tester, 'Выполненные работы', 'Осмотр тормозов');
      await enter(tester, 'Стоимость работ, ₽', '5600');
      final save = find.text('Сохранить заказ');
      await tester.ensureVisible(save);
      await tester.pump();
      await tester.runAsync(() => tester.tap(save));
      final order = find.text('А123ВС77 · Lada Vesta');
      await waitFor(tester, order);
      await tester.tap(order);
      await waitFor(tester, find.text('Осмотр тормозов'));
      final saved = await tester.runAsync(() async {
        final car = (await db.getCarByPlate('А123ВС77'))!;
        return (
          await db.getClient(car.clientId!),
          await db.getLastRepair(car.id!),
        );
      });
      expect(saved!.$1?.phone, '+7 987 654-32-10');
      expect(saved.$2?.date, orderDate(chosen));
      final edit = find.text('Редактировать заказ');
      await tester.ensureVisible(edit);
      await tester.tap(edit);
      await tester.pumpAndSettle();
      final editDate = find.byTooltip('Открыть календарь');
      await tester.ensureVisible(editDate);
      await tester.tap(editDate);
      await tester.pumpAndSettle();
      expect(dialog, findsOneWidget);
      await tester.tap(
        find.descendant(of: dialog, matching: find.text('Отмена')),
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(dateField).controller!.text,
        formatDate(orderDate(chosen)),
      );
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(db.close);
    }
  });

  testWidgets(
    'смена клиента сохраняет заказ и машину после повторного открытия базы',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final db = DatabaseHelper.instance;
      final folder = Directory.systemTemp.createTempSync('garage-client-test-');
      final path = '${folder.path}${Platform.pathSeparator}test.db';
      late int oldClientId;
      late int newClientId;
      late int carId;
      await tester.runAsync(() async {
        await db.openForTesting(path);
        oldClientId = await db.insertClient(
          const Client(name: 'Кирилл', createdAt: '2026-12-03'),
        );
        newClientId = await db.insertClient(
          const Client(
            name: 'Мария Иванова',
            phone: '+7 999 123-45-67',
            createdAt: '2026-12-03',
          ),
        );
        carId = await db.insertCar(
          Car(
            plateNumber: 'Н777СА78',
            brand: 'Volkswagen',
            model: 'Touareg',
            clientId: oldClientId,
          ),
        );
      });
      try {
        await tester.pumpWidget(DesktopApp(database: db));
        await enter(tester, 'Машина или клиент', 'Н777СА78');
        await waitFor(tester, find.text('Клиент · Кирилл'));
        await enter(tester, 'Текущий пробег, км', '84300');
        await enter(tester, 'Выполненные работы', 'Замена подвески');
        await enter(tester, 'Стоимость работ, ₽', '5600');
        final change = find.text('Изменить клиента');
        await tester.ensureVisible(change);
        await tester.tap(change);
        await waitFor(tester, find.text('Выбор клиента'));
        await tester.tap(find.text('Отмена'));
        await tester.pumpAndSettle();
        expect(find.text('Клиент · Кирилл'), findsOneWidget);
        await tester.tap(change);
        await waitFor(tester, field('Имя или телефон клиента'));
        await enter(tester, 'Имя или телефон клиента', '9991234567');
        await waitFor(tester, find.text('Мария Иванова'));
        await tester.tap(find.text('Мария Иванова'));
        await waitFor(tester, find.text('Клиент · Мария Иванова'));
        expect(find.text('Замена подвески'), findsOneWidget);
        final pending = await tester.runAsync(() => db.getCar(carId));
        expect(pending?.clientId, oldClientId);
        final save = find.text('Сохранить заказ');
        await tester.ensureVisible(save);
        await tester.pump();
        await tester.runAsync(() => tester.tap(save));
        await waitFor(tester, find.text('5 600 ₽'));
        final amount = tester.widget<Text>(find.text('5 600 ₽'));
        expect(amount.style?.fontWeight, FontWeight.w700);
        expect(amount.style?.fontSize, greaterThanOrEqualTo(16));
        expect(
          amount.style?.color,
          Theme.of(tester.element(find.text('5 600 ₽'))).colorScheme.primary,
        );
        await tester.pumpWidget(const SizedBox());
        final persisted = await tester.runAsync(() async {
          await db.openForTesting(path);
          final car = await db.getCar(carId);
          return (
            car,
            await db.getLastRepair(carId),
            await db.getCarsByClientId(oldClientId),
          );
        });
        expect(persisted!.$1?.clientId, newClientId);
        expect(persisted.$2?.works.single.description, 'Замена подвески');
        expect(persisted.$3, isEmpty);
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox());
        await tester.runAsync(db.close);
        folder.deleteSync(recursive: true);
      }
    },
  );

  testWidgets('подсказки марки открываются только после ввода', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final db = DatabaseHelper.instance;
    await tester.runAsync(() async {
      await db.openForTesting(inMemoryDatabasePath);
      await CarDatabaseService.instance.load();
    });
    try {
      await tester.pumpWidget(DesktopApp(database: db));
      await tester.tap(find.text('Создать машину'));
      await waitFor(tester, field('Марка'));
      await tester.tap(field('Марка'));
      await tester.pumpAndSettle();
      expect(find.text('Audi'), findsNothing);
      expect(find.text('BMW'), findsNothing);

      await enter(tester, 'Марка', 'б');
      await waitFor(tester, find.text('BMW'));
      expect(find.text('Audi'), findsNothing);
      await enter(tester, 'Марка', ' ');
      await tester.pumpAndSettle();
      expect(find.text('BMW'), findsNothing);

      await enter(tester, 'Марка', 'B');
      await waitFor(tester, find.text('BMW'));
      await tester.tap(find.text('BMW'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(field('Марка')).controller?.text, 'BMW');

      await enter(tester, 'Марка', 'Камри');
      final camry = find.text('Toyota · Camry');
      await waitFor(tester, camry);
      await tester.tap(camry);
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(field('Марка')).controller?.text,
        'Toyota',
      );
      expect(
        tester.widget<TextField>(field('Модель')).controller?.text,
        'Camry',
      );

      await enter(tester, 'Модель', 'рав 4');
      final rav4 = find.text('RAV4');
      await waitFor(tester, rav4);
      await tester.tap(rav4);
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(field('Модель')).controller?.text,
        'RAV4',
      );
    } finally {
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(db.close);
    }
  });

  testWidgets('новый номер произвольного формата сохраняется без контакта', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(700, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final db = DatabaseHelper.instance;
    await tester.runAsync(() async {
      await db.openForTesting(inMemoryDatabasePath);
    });
    try {
      await tester.pumpWidget(DesktopApp(database: db));
      final create = find.widgetWithText(OutlinedButton, 'Создать машину');
      expect(tester.widget<OutlinedButton>(create).onPressed, isNotNull);
      await tester.runAsync(() => tester.tap(create));
      await waitFor(tester, field('Госномер'));
      expect(tester.widget<TextField>(field('Госномер')).controller?.text, '');
      await tester.enterText(
        find.byKey(const Key('desktop-order-search')),
        'п294пр129',
      );
      await waitFor(tester, find.text('Ничего не найдено'));
      expect(tester.widget<OutlinedButton>(create).onPressed, isNotNull);
      await tester.runAsync(() => tester.tap(create));
      await waitFor(tester, field('Модель'));
      expect(
        tester.widget<TextField>(field('Госномер')).controller?.text,
        'П294ПР129',
      );
      await enter(tester, 'Госномер', 'п294пр 129');
      await enter(tester, 'Марка', 'Lada');
      await enter(tester, 'Модель', 'Своя модель для теста');
      await enter(tester, 'Текущий пробег, км', '100');
      await enter(tester, 'Выполненные работы', 'Осмотр');
      await enter(tester, 'Стоимость работ, ₽', '320');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump(const Duration(milliseconds: 300));
      final save = find.text('Сохранить заказ');
      await tester.ensureVisible(save);
      await tester.pump();
      await tester.runAsync(() => tester.tap(save));
      await waitFor(
        tester,
        find.text('П294ПР129 · Lada Своя модель для теста'),
      );
      final saved = await tester.runAsync(() => db.getCarByPlate('П294ПР129'));
      expect(saved, isNotNull);
      expect(saved?.clientId, isNull);
      await tester.tap(find.byTooltip('Новый заказ'));
      await tester.pump();
      await tester.enterText(
        find.byKey(const Key('desktop-order-search')),
        'п 294 пр-129',
      );
      await waitFor(tester, find.textContaining('Последний визит'));
      expect(tester.widget<OutlinedButton>(create).onPressed, isNull);
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(db.close);
    }
  });

  testWidgets(
    'сохранённый задним числом заказ виден, история помнит прокрутку',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final db = DatabaseHelper.instance;
      final saved = await tester.runAsync(() async {
        await db.openForTesting(inMemoryDatabasePath);
        final car = await db.insertCar(
          const Car(
            clientId: null,
            plateNumber: 'А123ВС77',
            brand: 'Toyota',
            model: 'Camry',
          ),
        );
        final saved = await db.insertRepair(
          Repair(carId: car, date: '2025-01-01', notes: 'Заказ задним числом'),
          works: const [
            RepairWork(repairId: 0, description: 'Старый заказ', price: 500),
          ],
        );
        for (var index = 0; index < 41; index++) {
          await db.insertRepair(
            Repair(carId: car, date: '2026-01-01'),
            works: [
              RepairWork(repairId: 0, description: 'Осмотр $index', price: 100),
            ],
          );
        }
        return saved;
      });
      try {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: DesktopHistory(database: db, savedRepair: saved),
            ),
          ),
        );
        final savedRow = find.byKey(ValueKey<int>(saved!));
        await waitFor(tester, savedRow);
        expect(find.text('Только что сохранён'), findsOneWidget);
        expect(find.byType(AlertDialog), findsNothing);
        await tester.tap(savedRow);
        await waitFor(tester, find.text('Заметка · Заказ задним числом'));
        await tester.tap(find.text('Закрыть'));
        await tester.pumpAndSettle();

        final list = find.byType(ListView);
        final scroller = find.descendant(
          of: list,
          matching: find.byType(Scrollable),
        );
        final position = tester.state<ScrollableState>(scroller).position;
        position.jumpTo(500);
        await tester.pumpAndSettle();
        final row = find.descendant(of: list, matching: find.byType(ListTile));
        await tester.tap(row.hitTestable().first);
        await waitFor(tester, find.text('Получено · 100 ₽'));
        await tester.tap(find.text('Закрыть'));
        await tester.pumpAndSettle();
        expect(position.pixels, 500);
        expect(savedRow, findsOneWidget);
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox());
        await tester.runAsync(db.close);
      }
    },
  );

  testWidgets(
    'единый поиск, выбор автомобиля клиента, двойное нажатие и история',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final db = DatabaseHelper.instance;
      final capture = Platform.environment['GARAGE_TEST_SNAPSHOT'];
      final boundary = GlobalKey();
      await tester.runAsync(() async {
        if (capture != null && Platform.isWindows) {
          final font = File(
            '${Platform.environment['WINDIR']}\\Fonts\\segoeui.ttf',
          );
          await (FontLoader('Segoe UI')..addFont(
                font.readAsBytes().then((bytes) => ByteData.sublistView(bytes)),
              ))
              .load();
          final icons = Platform.environment['GARAGE_TEST_ICONS'];
          if (icons != null) {
            await (FontLoader('MaterialIcons')..addFont(
                  File(
                    icons,
                  ).readAsBytes().then((bytes) => ByteData.sublistView(bytes)),
                ))
                .load();
          }
        }
        await db.openForTesting(inMemoryDatabasePath);
        final client = await db.insertClient(
          const Client(
            name: 'Алексей Петров',
            phone: '+7 977 000-12-34',
            createdAt: '2026-12-03',
          ),
        );
        await db.insertCar(
          Car(
            clientId: client,
            plateNumber: 'А123ВС77',
            brand: 'Lada',
            model: 'Vesta',
          ),
        );
        await db.insertCar(
          Car(
            clientId: client,
            plateNumber: 'Т802ЕР50',
            brand: 'Renault',
            model: 'Logan',
          ),
        );
      });
      try {
        await tester.pumpWidget(
          RepaintBoundary(
            key: boundary,
            child: DesktopApp(database: db),
          ),
        );
        await tester.enterText(
          find.byKey(const Key('desktop-order-search')),
          'петров',
        );
        await waitFor(tester, find.text('Алексей Петров'));
        await tester.runAsync(() => tester.tap(find.text('Алексей Петров')));
        await waitFor(tester, find.text('Т802ЕР50'));
        expect(find.text('А123ВС77'), findsOneWidget);
        await tester.runAsync(() => tester.tap(find.text('Т802ЕР50')));
        await waitFor(tester, field('Текущий пробег, км'));

        await enter(tester, 'Текущий пробег, км', '84600');
        await enter(tester, 'Выполненные работы', 'Замена масла');
        await enter(tester, 'Заметка на следующий визит', 'Проверить течь');
        await enter(tester, 'Стоимость работ, ₽', '3200,50');
        if (capture != null) {
          await tester.pump(const Duration(milliseconds: 300));
          await tester.runAsync(() async {
            final image =
                await (boundary.currentContext!.findRenderObject()!
                        as RenderRepaintBoundary)
                    .toImage();
            try {
              final png = (await image.toByteData(
                format: ui.ImageByteFormat.png,
              ))!;
              await File(capture).writeAsBytes(png.buffer.asUint8List());
            } finally {
              image.dispose();
            }
          });
        }
        await tester.ensureVisible(find.text('Добавить запчасть'));
        await tester.tap(find.text('Добавить запчасть'));
        await tester.pump();
        await enter(tester, 'Название запчасти', 'Фильтр');
        await enter(tester, 'Закупка, ₽', '300');
        await enter(tester, 'Цена клиенту, ₽', '700');
        final save = find.text('Сохранить заказ');
        await tester.ensureVisible(save);
        await tester.pump(const Duration(milliseconds: 300));
        await tester.runAsync(() async {
          await tester.tap(save);
          await tester.tap(save);
        });

        final order = find.text('Т802ЕР50 · Renault Logan');
        await waitFor(tester, order);
        expect(find.byType(AlertDialog), findsNothing);
        await tester.tap(order);
        await waitFor(tester, find.text('Замена масла'));
        expect(find.text('Пробег · 84600 км'), findsOneWidget);
        expect(find.text('Фильтр'), findsOneWidget);
        expect(find.text('Записать оплату'), findsNothing);
        await waitFor(tester, find.text('Получено · ${orderMoney(3900.5)}'));
        final edit = find.text('Редактировать заказ');
        await tester.ensureVisible(edit);
        await tester.tap(edit);
        await tester.pump(const Duration(milliseconds: 300));
        await enter(tester, 'Пробег, км', '84601');
        await tester.runAsync(
          () => tester.tap(find.text('Сохранить изменения')),
        );
        await waitFor(tester, find.text('Пробег · 84601 км'));
        await tester.tap(find.text('Закрыть'));
        await tester.pumpAndSettle();
        await enter(tester, 'Поиск по госномеру', 't 802 ep 50');
        await waitFor(tester, order);
        await tester.tap(order);
        await waitFor(tester, find.text('Заметка · Проверить течь'));
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(
          tester
              .widget<TextField>(field('Поиск по госномеру'))
              .controller
              ?.text,
          't 802 ep 50',
        );
        final rows = await tester.runAsync(db.getAllRepairs);
        expect(rows, hasLength(1));

        await tester.tap(find.text('Календарь'));
        await waitFor(
          tester,
          find.text('Получено за месяц · ${orderMoney(3900.5)}'),
        );
        await tester.tap(find.text(orderMoney(3900.5)));
        await waitFor(
          tester,
          find.text('Получено за день · ${orderMoney(3900.5)}'),
        );
        await waitFor(tester, find.text('Т802ЕР50 · Renault Logan'));
        await tester.tap(order);
        await waitFor(tester, find.text('Пробег · 84601 км'));
        await tester.tap(find.text('Закрыть'));
        await tester.pumpAndSettle();
        expect(find.text('К месяцу'), findsOneWidget);

        await tester.tap(find.text('Новый заказ'));
        await tester.pump();
        await tester.enterText(
          find.byKey(const Key('desktop-order-search')),
          't802ep50',
        );
        await waitFor(tester, find.text('Заметка · Проверить течь'));
        expect(find.textContaining('Последний визит'), findsOneWidget);
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox());
        await tester.runAsync(db.close);
      }
    },
  );
}
