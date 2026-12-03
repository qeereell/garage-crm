import 'package:flutter_test/flutter_test.dart';
import 'package:garage_crm/models/repair.dart';
import 'package:garage_crm/models/repair_part.dart';
import 'package:garage_crm/models/repair_work.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('total_earned = работы + (клиенту − закупка) по запчастям', () {
    final works = [
      const RepairWork(repairId: 1, description: 'Замена масла', price: 2000),
    ];
    final parts = [
      const RepairPart(
        repairId: 1,
        name: 'Масло',
        purchasePrice: 2500,
        clientPrice: 3000,
      ),
    ];

    // 2000 + (3000 - 2500) = 2500
    expect(
      Repair.calculateTotalEarned(works: works, parts: parts),
      2500,
    );
  });

  test('несколько работ и запчастей', () {
    final works = [
      const RepairWork(repairId: 1, description: 'Замена масла', price: 1500),
      const RepairWork(repairId: 1, description: 'Диагностика', price: 800),
    ];
    final parts = [
      const RepairPart(
        repairId: 1,
        name: 'Масло',
        purchasePrice: 900,
        clientPrice: 1400,
      ),
      const RepairPart(
        repairId: 1,
        name: 'Фильтр',
        purchasePrice: 300,
        clientPrice: 500,
      ),
    ];

    // 2300 + (500 + 200) = 3000
    expect(
      Repair.calculateTotalEarned(works: works, parts: parts),
      3000,
    );
  });
}
