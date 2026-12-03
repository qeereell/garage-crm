import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:garage_crm/database/database_helper.dart';
import 'package:garage_crm/models/car.dart';
import 'package:garage_crm/models/client.dart';
import 'package:garage_crm/models/repair.dart';
import 'package:garage_crm/models/repair_part.dart';
import 'package:garage_crm/models/repair_work.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  final helper = DatabaseHelper.instance;
  late Directory fixture;
  late String path;

  setUpAll(DatabaseHelper.initialize);
  setUp(() async {
    fixture = await Directory.systemTemp.createTemp('garage-desktop-db-');
    path = p.join(fixture.path, 'test.db');
  });
  tearDown(() async {
    await helper.close();
    await fixture.delete(recursive: true);
  });

  test(
    'частичные оплаты привязаны к датам платежей, запчасти отделены от работ',
    () async {
      await helper.openForTesting(path);
      final client = await helper.insertCar(
        const Car(
          clientId: null,
          plateNumber: 'А123ВС77',
          brand: 'Lada',
          model: 'Vesta',
        ),
      );
      final id = await helper.insertRepair(
        Repair(carId: client, date: '2026-12-03'),
        works: const [
          RepairWork(repairId: 0, description: 'Замена масла', price: 1800),
        ],
        parts: const [
          RepairPart(
            repairId: 0,
            name: 'Фильтр',
            purchasePrice: 300,
            clientPrice: 700,
          ),
        ],
      );
      Future<void> pay(String date, int amount, String token) =>
          helper.recordPayment(
            repairId: id,
            date: date,
            amountMinor: amount,
            requestId: token,
          );
      await Future.wait([
        pay('2026-12-05', 100005, 'first'),
        pay('2026-12-05', 100005, 'first'),
      ]);
      await pay('2027-01-03', 149995, 'second');
      expect(await helper.paymentTotalsByDate('2026-12-01', '2027-01-01'), {
        '2026-12-05': 1000.05,
      });
      expect(await helper.paymentTotalsByDate('2027-01-01', '2027-02-01'), {
        '2027-01-03': 1499.95,
      });
      expect(await helper.workTotalsByDate('2026-12-01', '2027-01-01'), {
        '2026-12-03': 1800,
      });
      expect(await helper.getPayments(id), hasLength(2));
      expect(await helper.suggestWorks('замена'), ['Замена масла']);
      expect(await helper.seedDemoData(), isFalse);
      final snapshot = p.join(fixture.path, 'payments.db');
      await helper.createBackup(snapshot);
      await helper.deleteRepair(id);
      expect(await helper.getPayments(id), isEmpty);
      await helper.restoreBackup(snapshot);
      expect(await helper.getPayments(id), hasLength(2));
      expect((await helper.getRepair(id))?.parts.single.clientPrice, 700);
    },
  );

  test(
    'снимок SQLite восстанавливается на изолированной базе, неверная копия отклоняется',
    () async {
      await helper.openForTesting(path);
      final car = await helper.insertCar(
        const Car(
          clientId: null,
          plateNumber: 'А123ВС77',
          brand: 'Lada',
          model: 'Vesta',
        ),
      );
      final backup = p.join(fixture.path, 'copy.db');
      await helper.createBackup(backup);
      await helper.insertCar(
        const Car(
          clientId: null,
          plateNumber: 'В321НК77',
          brand: 'Kia',
          model: 'Rio',
        ),
      );
      final broken = p.join(fixture.path, 'broken.db');
      await File(broken).writeAsString('not SQLite');
      await expectLater(helper.restoreBackup(broken), throwsA(anything));
      expect(await helper.getAllCars(), hasLength(2));
      await helper.restoreBackup(backup);
      expect((await helper.getAllCars()).single.id, car);
      expect(await helper.getCarByPlate('В321НК77'), isNull);
    },
  );

  test('итоги включают работы и запчасти и учитывают перенос заказа', () async {
    await helper.openForTesting(path);
    final car = await helper.insertCar(
      const Car(
        clientId: null,
        plateNumber: 'А123ВС77',
        brand: 'Lada',
        model: 'Vesta',
      ),
    );
    final id = await helper.insertRepair(
      Repair(carId: car, date: '2026-12-03', notes: 'Проверить фильтр'),
      works: const [RepairWork(repairId: 0, description: 'ТО', price: 250)],
      parts: const [
        RepairPart(
          repairId: 0,
          name: 'Фильтр',
          purchasePrice: 40,
          clientPrice: 100,
        ),
      ],
    );
    expect(await helper.workTotalsByDate('2026-12-01', '2027-01-01'), {
      '2026-12-03': 250,
    });
    await helper.recordPayment(
      repairId: id,
      date: '2027-02-01',
      amountMinor: 2500,
      requestId: 'legacy-partial-payment',
    );
    expect(await helper.orderTotalsByDate('2026-12-01', '2027-01-01'), {
      '2026-12-03': 350,
    });
    final repair = (await helper.getRepair(id))!;
    await helper.updateRepair(
      repair.copyWith(date: '2027-01-04', mileage: 1000),
      works: const [
        RepairWork(repairId: 0, description: 'Замена фильтра', price: 420.5),
      ],
    );
    expect(await helper.workTotalsByDate('2026-12-01', '2027-01-01'), isEmpty);
    expect(await helper.workTotalsByDate('2027-01-01', '2027-02-01'), {
      '2027-01-04': 420.5,
    });
    expect(await helper.orderTotalsByDate('2027-01-01', '2027-02-01'), {
      '2027-01-04': 520.5,
    });
    expect(await helper.orderTotalsByDate('2027-02-01', '2027-03-01'), isEmpty);
    expect(await helper.getPayments(id), [(date: '2027-02-01', amount: 25.0)]);
    final day = await helper.getRecentRepairs(
      fromDate: '2027-01-04',
      beforeDate: '2027-01-05',
    );
    expect(day.single.id, id);
    expect(day.single.workTotal, 420.5);
    expect((await helper.getRepair(id))?.parts.single.name, 'Фильтр');
  });

  Future<int> save(
    String token,
    String plate, {
    int? carId,
    int? clientId,
    Client? newClient,
  }) => helper.saveDesktopOrder(
    requestId: token,
    car: Car(
      id: carId,
      clientId: clientId,
      plateNumber: plate,
      brand: 'Lada',
      model: 'Веста',
    ),
    newClient: newClient,
    repair: const Repair(
      carId: 0,
      date: '2026-12-03',
      mileage: 84600,
      notes: 'Проверить течь',
    ),
    works: const [
      RepairWork(repairId: 0, description: 'Замена масла', price: 3200.5),
    ],
  );

  test(
    'заказ сохраняется один раз, полный номер и регион определяют машину',
    () async {
      await helper.openForTesting(path);
      final ids = await Future.wait([
        save('same', 'a123bc 77'),
        save('same', 'А123ВС77'),
      ]);
      expect(ids.first, ids.last);
      final first = (await helper.getCarByPlate('А123ВС77'))!;
      expect(first.clientId, isNull);
      await save('repeat', 'А123ВС77', carId: first.id);
      await save('another', 'А123ВС177');
      final db = await helper.database;
      expect(await db.query('cars'), hasLength(2));
      expect(await db.query('repairs'), hasLength(3));
      expect(await db.query('clients'), isEmpty);

      await helper.openForTesting(path);
      final history = await helper.getRecentRepairs(query: 'a 123 bc 77');
      expect(history, hasLength(2));
      expect(history.first.carId, first.id);
      expect(history.first.workTotal, 3200.5);
      expect(
        (await helper.getRepair(history.first.id))?.notes,
        'Проверить течь',
      );
      expect((await helper.getLastRepair(first.id!))?.mileage, 84600);
      expect((await helper.searchDesktop('веста')).cars, hasLength(2));
      expect((await helper.searchDesktop('lada веста')).cars, hasLength(2));
    },
  );

  test(
    'номера произвольной длины сохраняются и находятся без дублей',
    () async {
      await helper.openForTesting(path);
      await save('short', '17');
      await save('long', 'GJ-170000042');
      await save('another-long', 'GJ-1700000422');
      final car = (await helper.getCarByPlate('GJ170000042'))!;

      await expectLater(save('duplicate', 'gj 170000042'), throwsStateError);
      await expectLater(
        save('wrong-car', 'GJ170000043', carId: car.id),
        throwsStateError,
      );
      await save('repeat-long', 'gj 170000042', carId: car.id);

      await helper.openForTesting(path);
      expect(
        (await helper.searchDesktop('17')).cars.first.car.plateNumber,
        '17',
      );
      expect(
        (await helper.searchDesktop('gj 170000042')).cars.first.car.id,
        car.id,
      );
      expect(
        await helper.getRecentRepairs(query: 'gj 170000042', carId: car.id),
        hasLength(2),
      );
    },
  );

  test(
    'клиент, машина и заказ откатываются вместе; повторная попытка успешна',
    () async {
      await helper.openForTesting(path);
      final db = await helper.database;
      const client = Client(
        name: 'Алексей Петров',
        phone: '+7 (999) 555-12-34',
        createdAt: '2026-12-03',
      );
      await db.execute(
        "CREATE TRIGGER reject_work BEFORE INSERT ON repair_works "
        "BEGIN SELECT RAISE(ABORT, 'fixture failure'); END",
      );
      await expectLater(
        save('retry', 'А123ВС77', newClient: client),
        throwsA(isA<DatabaseException>()),
      );
      for (final table in ['clients', 'cars', 'repairs', 'repair_works']) {
        expect(await db.query(table), isEmpty);
      }
      await db.execute('DROP TRIGGER reject_work');
      await save('retry', 'А123ВС77', newClient: client);
      final contacts = (await helper.searchDesktop('петров')).clients;
      expect(contacts, hasLength(1));
      expect(
        (await helper.searchDesktop('8 999 555 12 34')).clients.single.id,
        contacts.single.id,
      );
      await save('second-car', 'В321НК77', clientId: contacts.single.id);
      expect(await helper.getCarsByClientId(contacts.single.id!), hasLength(2));
    },
  );

  test(
    'миграция v5 оставляет заказ, работы и старую связь; регион добавляется явно',
    () async {
      final old = await openDatabase(
        path,
        version: 5,
        onCreate: (db, version) async {
          await db.execute(
            'CREATE TABLE clients(id INTEGER PRIMARY KEY, name TEXT, '
            'phone TEXT, notes TEXT, created_at TEXT)',
          );
          await db.execute(
            'CREATE TABLE cars(id INTEGER PRIMARY KEY AUTOINCREMENT, '
            'client_id INTEGER NOT NULL REFERENCES clients(id) ON DELETE CASCADE, '
            'plate_number TEXT NOT NULL UNIQUE, vin TEXT, brand TEXT, model TEXT, '
            'brand_id TEXT, year INTEGER, image_path TEXT, created_at TEXT)',
          );
          await db.execute(
            'CREATE TABLE repairs(id INTEGER PRIMARY KEY, '
            'car_id INTEGER NOT NULL REFERENCES cars(id) ON DELETE CASCADE, '
            'date TEXT, mileage INTEGER, total_earned REAL, notes TEXT, created_at TEXT)',
          );
          await db.execute(
            'CREATE TABLE repair_works(id INTEGER PRIMARY KEY, '
            'repair_id INTEGER REFERENCES repairs(id) ON DELETE CASCADE, description TEXT, price REAL)',
          );
          await db.execute(
            'CREATE TABLE repair_parts(id INTEGER PRIMARY KEY, '
            'repair_id INTEGER REFERENCES repairs(id) ON DELETE CASCADE)',
          );
          await db.execute(
            "INSERT INTO clients VALUES(4,'Алексей',NULL,NULL,'2025-01-01')",
          );
          await db.execute(
            "INSERT INTO cars VALUES(6,4,'a 123 bc',NULL,'Lada','Веста',NULL,2000,NULL,'2025-01-01')",
          );
          await db.execute(
            "INSERT INTO repairs VALUES(7,6,'2025-01-01',12000,500,'Старая заметка','2025-01-01')",
          );
          await db.execute(
            "INSERT INTO repair_works VALUES(8,7,'Старая работа',500)",
          );
        },
      );
      await old.close();
      await helper.openForTesting(path);
      final oldCopy = fixture.listSync().whereType<File>().singleWhere(
        (entry) => p.basename(entry.path).startsWith('test.db.before-v'),
      );
      final original = await openDatabase(oldCopy.path, readOnly: true);
      expect(await original.getVersion(), 5);
      expect((await original.query('repairs')).single['id'], 7);
      await original.close();
      final db = await helper.database;
      expect(await db.getVersion(), 7);
      expect((await db.rawQuery('PRAGMA foreign_key_check')), isEmpty);
      expect(
        (await db.rawQuery('PRAGMA foreign_keys')).single.values.single,
        1,
      );
      expect(await helper.getCarByPlate('А123ВС77'), isNull);
      expect(
        (await helper.searchDesktop('A123BC77')).cars.single.car.plateNumber,
        'А123ВС',
      );
      expect(
        (await helper.getLastRepair(6))?.works.single.description,
        'Старая работа',
      );
      await save('another-region', 'А123ВС177');
      await save('restore-region', 'А123ВС77', carId: 6);
      expect((await helper.getCarByPlate('А123ВС77'))?.clientId, 4);
      expect(
        (await helper.getRecentRepairs(
          query: 'а123вс 77',
        )).map((item) => item.carId),
        [6, 6],
      );
    },
  );
}
