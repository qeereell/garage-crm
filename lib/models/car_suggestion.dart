import 'car.dart';

/// Автомобиль с именем клиента — для автодополнения по госномеру.
class CarSuggestion {
  final Car car;
  final String clientName;
  final String? clientPhone;

  const CarSuggestion({
    required this.car,
    required this.clientName,
    this.clientPhone,
  });

  String get subtitle {
    final carLabel = '${car.brand} ${car.model}'.trim();
    if (clientPhone == null || clientPhone!.isEmpty) {
      return '$clientName · $carLabel';
    }
    return '$clientName · $carLabel · $clientPhone';
  }

  factory CarSuggestion.fromMap(Map<String, Object?> map) {
    return CarSuggestion(
      car: Car.fromMap(map),
      clientName: map['client_name'] as String? ?? '',
      clientPhone: map['client_phone'] as String?,
    );
  }
}
