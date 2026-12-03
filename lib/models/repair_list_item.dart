/// Элемент списка ремонтов на главном экране.
class RepairListItem {
  final int id;
  final int carId;
  final int? clientId;
  final String date;
  final String plateNumber;
  final String brand;
  final String model;
  final String clientName;
  final String? clientPhone;
  final String worksSummary;
  final double totalEarned;
  final double workTotal;

  const RepairListItem({
    required this.id,
    required this.carId,
    required this.clientId,
    required this.date,
    required this.plateNumber,
    required this.brand,
    required this.model,
    required this.clientName,
    this.clientPhone,
    required this.worksSummary,
    required this.totalEarned,
    this.workTotal = 0,
  });

  String get carTitle => '$brand $model'.trim();

  String get primaryWork {
    if (worksSummary == 'Без описания работ') return 'Без работ';
    return worksSummary.split(' · ').first;
  }

  factory RepairListItem.fromMap(Map<String, Object?> map) {
    final summary = (map['works_summary'] as String?)?.trim();
    return RepairListItem(
      id: map['id'] as int,
      carId: map['car_id'] as int,
      clientId: map['client_id'] as int?,
      date: map['date'] as String,
      plateNumber: map['plate_number'] as String,
      brand: (map['brand'] as String?) ?? '',
      model: (map['model'] as String?) ?? '',
      clientName: map['client_name'] as String? ?? '',
      clientPhone: map['client_phone'] as String?,
      worksSummary: (summary == null || summary.isEmpty)
          ? 'Без описания работ'
          : summary,
      totalEarned: (map['total_earned'] as num?)?.toDouble() ?? 0,
      workTotal: (map['work_total'] as num?)?.toDouble() ?? 0,
    );
  }
}
