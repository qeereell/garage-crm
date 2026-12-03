import 'package:flutter_test/flutter_test.dart';
import 'package:garage_crm/database/database_helper.dart';
import 'package:garage_crm/models/car.dart';
import 'package:garage_crm/models/client.dart';
import 'package:garage_crm/models/repair.dart';
import 'package:garage_crm/models/repair_part.dart';
import 'package:garage_crm/models/repair_work.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late DatabaseHelper helper;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    helper = DatabaseHelper.instance;
    await helper.openForTesting(inMemoryDatabasePath);
  });

  tearDown(() async {
    await helper.close();
  });

  test('CRUD + пересчёт total_earned при сохранении ремонта', () async {
    final clientId = await helper.insertClient(
      Client(
        name: 'Иван Петров',
        phone: '+79001234567',
        notes: 'Постоянный',
        createdAt: DateTime.now().toIso8601String(),
      ),
    );

    final carId = await helper.insertCar(
      Car(
        clientId: clientId,
        plateNumber: 'А123ВС777',
        vin: 'XTA11111111111111',
        brand: 'Lada',
        model: 'Vesta',
        year: 2020,
      ),
    );

    final repairId = await helper.insertRepair(
      Repair(
        carId: carId,
        date: '2026-07-20',
        mileage: 45000,
        notes: 'ТО',
      ),
      works: const [
        RepairWork(repairId: 0, description: 'Замена масла', price: 1500),
        RepairWork(repairId: 0, description: 'Диагностика', price: 800),
      ],
      parts: const [
        RepairPart(
          repairId: 0,
          name: 'Масло 5W-40',
          articleNumber: 'OIL-540',
          purchasePrice: 900,
          clientPrice: 1400,
        ),
        RepairPart(
          repairId: 0,
          name: 'Фильтр масляный',
          purchasePrice: 300,
          clientPrice: 500,
        ),
      ],
    );

    final repair = await helper.getRepair(repairId);
    expect(repair, isNotNull);
    expect(repair!.totalEarned, 3000);
    expect(repair.works, hasLength(2));
    expect(repair.parts, hasLength(2));

    await helper.insertRepairWork(
      RepairWork(
        repairId: repairId,
        description: 'Сход-развал',
        price: 1000,
      ),
    );
    expect((await helper.getRepair(repairId))!.totalEarned, 4000);

    final filter = repair.parts.firstWhere((p) => p.name.contains('Фильтр'));
    await helper.deleteRepairPart(filter.id!);
    expect((await helper.getRepair(repairId))!.totalEarned, 3800);

    await helper.deleteClient(clientId);
    expect(await helper.getClient(clientId), isNull);
    expect(await helper.getCar(carId), isNull);
  });
}
