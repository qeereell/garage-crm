import 'car.dart';

/// Автомобиль клиента со статистикой ремонтов для карточки клиента.
class CarSummary {
  final Car car;
  final int repairCount;
  final String? lastRepairDate;
  final String? lastRepairSummary;

  const CarSummary({
    required this.car,
    required this.repairCount,
    this.lastRepairDate,
    this.lastRepairSummary,
  });

  factory CarSummary.fromMap(Map<String, Object?> map) {
    final summary = (map['last_repair_summary'] as String?)?.trim();
    return CarSummary(
      car: Car.fromMap(map),
      repairCount: (map['repair_count'] as num?)?.toInt() ?? 0,
      lastRepairDate: map['last_repair_date'] as String?,
      lastRepairSummary:
          (summary == null || summary.isEmpty) ? null : summary,
    );
  }
}
