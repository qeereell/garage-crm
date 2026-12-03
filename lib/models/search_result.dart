import 'car_suggestion.dart';
import 'client.dart';

/// Результат поиска по клиентам и автомобилям.
class SearchResult {
  final List<Client> clients;
  final List<CarSuggestion> cars;

  const SearchResult({
    this.clients = const [],
    this.cars = const [],
  });

  bool get isEmpty => clients.isEmpty && cars.isEmpty;
}
