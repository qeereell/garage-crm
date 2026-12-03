class Car {
  final int? id;
  final int? clientId;
  final String plateNumber;
  final String? vin;
  final String brand;
  final String model;
  final String? brandId;
  final int? year;
  final String? imagePath;
  final String? createdAt;

  const Car({
    this.id,
    required this.clientId,
    required this.plateNumber,
    this.vin,
    required this.brand,
    required this.model,
    this.brandId,
    this.year,
    this.imagePath,
    this.createdAt,
  });

  Car copyWith({
    int? id,
    int? clientId,
    String? plateNumber,
    String? vin,
    String? brand,
    String? model,
    String? brandId,
    int? year,
    String? imagePath,
    String? createdAt,
  }) {
    return Car(
      id: id ?? this.id,
      clientId: clientId ?? this.clientId,
      plateNumber: plateNumber ?? this.plateNumber,
      vin: vin ?? this.vin,
      brand: brand ?? this.brand,
      model: model ?? this.model,
      brandId: brandId ?? this.brandId,
      year: year ?? this.year,
      imagePath: imagePath ?? this.imagePath,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  String get title => '$brand $model'.trim();

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'client_id': clientId,
      'plate_number': plateNumber,
      'vin': vin,
      'brand': brand,
      'model': model,
      'brand_id': brandId,
      'year': year,
      'image_path': imagePath,
      'created_at': createdAt,
    };
  }

  factory Car.fromMap(Map<String, Object?> map) {
    return Car(
      id: map['id'] as int?,
      clientId: map['client_id'] as int?,
      plateNumber: map['plate_number'] as String,
      vin: map['vin'] as String?,
      brand: map['brand'] as String,
      model: map['model'] as String,
      brandId: map['brand_id'] as String?,
      year: map['year'] as int?,
      imagePath: map['image_path'] as String?,
      createdAt: map['created_at'] as String?,
    );
  }
}
