import 'repair_part.dart';
import 'repair_work.dart';

class Repair {
  final int? id;
  final int carId;
  final String date;
  final int? mileage;
  final double totalEarned;
  final String? notes;
  final String? createdAt;
  final List<RepairWork> works;
  final List<RepairPart> parts;

  const Repair({
    this.id,
    required this.carId,
    required this.date,
    this.mileage,
    this.totalEarned = 0,
    this.notes,
    this.createdAt,
    this.works = const [],
    this.parts = const [],
  });

  /// Заработок = сумма работ + маржа запчастей (клиенту − закупка).
  static double calculateTotalEarned({
    required List<RepairWork> works,
    required List<RepairPart> parts,
  }) {
    final worksSum = works.fold<double>(0, (sum, w) => sum + w.price);
    final partsMargin =
        parts.fold<double>(0, (sum, p) => sum + p.margin);
    return worksSum + partsMargin;
  }

  Repair copyWith({
    int? id,
    int? carId,
    String? date,
    int? mileage,
    double? totalEarned,
    String? notes,
    String? createdAt,
    List<RepairWork>? works,
    List<RepairPart>? parts,
  }) {
    return Repair(
      id: id ?? this.id,
      carId: carId ?? this.carId,
      date: date ?? this.date,
      mileage: mileage ?? this.mileage,
      totalEarned: totalEarned ?? this.totalEarned,
      notes: notes ?? this.notes,
      createdAt: createdAt ?? this.createdAt,
      works: works ?? this.works,
      parts: parts ?? this.parts,
    );
  }

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'car_id': carId,
      'date': date,
      'mileage': mileage,
      'total_earned': totalEarned,
      'notes': notes,
      'created_at': createdAt,
    };
  }

  factory Repair.fromMap(Map<String, Object?> map) {
    return Repair(
      id: map['id'] as int?,
      carId: map['car_id'] as int,
      date: map['date'] as String,
      mileage: map['mileage'] as int?,
      totalEarned: (map['total_earned'] as num?)?.toDouble() ?? 0,
      notes: map['notes'] as String?,
      createdAt: map['created_at'] as String?,
    );
  }
}
