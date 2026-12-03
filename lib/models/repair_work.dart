class RepairWork {
  final int? id;
  final int repairId;
  final String description;
  final double price;

  const RepairWork({
    this.id,
    required this.repairId,
    required this.description,
    required this.price,
  });

  RepairWork copyWith({
    int? id,
    int? repairId,
    String? description,
    double? price,
  }) {
    return RepairWork(
      id: id ?? this.id,
      repairId: repairId ?? this.repairId,
      description: description ?? this.description,
      price: price ?? this.price,
    );
  }

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'repair_id': repairId,
      'description': description,
      'price': price,
    };
  }

  factory RepairWork.fromMap(Map<String, Object?> map) {
    return RepairWork(
      id: map['id'] as int?,
      repairId: map['repair_id'] as int,
      description: map['description'] as String,
      price: (map['price'] as num).toDouble(),
    );
  }
}
