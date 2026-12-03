class RepairPart {
  final int? id;
  final int repairId;
  final String name;
  final String? articleNumber;
  final double purchasePrice;
  final double clientPrice;

  const RepairPart({
    this.id,
    required this.repairId,
    required this.name,
    this.articleNumber,
    required this.purchasePrice,
    required this.clientPrice,
  });

  /// Маржа по запчасти: цена клиенту − закупка.
  double get margin => clientPrice - purchasePrice;

  RepairPart copyWith({
    int? id,
    int? repairId,
    String? name,
    String? articleNumber,
    double? purchasePrice,
    double? clientPrice,
  }) {
    return RepairPart(
      id: id ?? this.id,
      repairId: repairId ?? this.repairId,
      name: name ?? this.name,
      articleNumber: articleNumber ?? this.articleNumber,
      purchasePrice: purchasePrice ?? this.purchasePrice,
      clientPrice: clientPrice ?? this.clientPrice,
    );
  }

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'repair_id': repairId,
      'name': name,
      'article_number': articleNumber,
      'purchase_price': purchasePrice,
      'client_price': clientPrice,
    };
  }

  factory RepairPart.fromMap(Map<String, Object?> map) {
    return RepairPart(
      id: map['id'] as int?,
      repairId: map['repair_id'] as int,
      name: map['name'] as String,
      articleNumber: map['article_number'] as String?,
      purchasePrice: (map['purchase_price'] as num).toDouble(),
      clientPrice: (map['client_price'] as num).toDouble(),
    );
  }
}
