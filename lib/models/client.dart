class Client {
  final int? id;
  final String name;
  final String? phone;
  final String? notes;
  final String createdAt;

  const Client({
    this.id,
    required this.name,
    this.phone,
    this.notes,
    required this.createdAt,
  });

  Client copyWith({
    int? id,
    String? name,
    String? phone,
    String? notes,
    String? createdAt,
  }) {
    return Client(
      id: id ?? this.id,
      name: name ?? this.name,
      phone: phone ?? this.phone,
      notes: notes ?? this.notes,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'name': name,
      'phone': phone,
      'notes': notes,
      'created_at': createdAt,
    };
  }

  factory Client.fromMap(Map<String, Object?> map) {
    return Client(
      id: map['id'] as int?,
      name: map['name'] as String,
      phone: map['phone'] as String?,
      notes: map['notes'] as String?,
      createdAt: map['created_at'] as String,
    );
  }
}
