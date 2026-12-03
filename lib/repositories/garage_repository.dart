import '../database/database_helper.dart';
import '../models/car.dart';
import '../models/car_summary.dart';
import '../models/car_suggestion.dart';
import '../models/client.dart';
import '../models/repair.dart';
import '../models/repair_list_item.dart';
import '../models/repair_part.dart';
import '../models/repair_work.dart';
import '../models/search_result.dart';

/// Репозиторий — единая точка доступа к данным CRM.
class GarageRepository {
  GarageRepository(this._db);
  final DatabaseHelper _db;

  Future<void> seedDemoDataIfEmpty() => _db.seedDemoData();

  // Clients
  Future<List<Client>> getClients() => _db.getClients();
  Future<Client?> getClientById(int id) => _db.getClientById(id);
  Future<int> insertClient(Client client) => _db.insertClient(client);
  Future<int> updateClient(Client client) => _db.updateClient(client);
  Future<int> deleteClient(int id) => _db.deleteClient(id);
  Future<List<Client>> searchClients(String q) => _db.searchClients(q);

  // Cars
  Future<Car?> getCar(int id) => _db.getCar(id);
  Future<List<Car>> getCarsByClientId(int id) => _db.getCarsByClientId(id);
  Future<List<CarSummary>> getCarSummariesByClientId(int id) =>
      _db.getCarSummariesByClientId(id);
  Future<int> insertCar(Car car) => _db.insertCar(car);
  Future<int> updateCar(Car car) => _db.updateCar(car);
  Future<int> deleteCar(int id) => _db.deleteCar(id);
  Future<Car?> getCarByPlate(String plate) => _db.getCarByPlate(plate);
  Future<List<CarSuggestion>> searchCarsByPlate(String q) =>
      _db.searchCarsByPlate(q);
  Future<CarSuggestion> createClientWithCar({
    required String clientName,
    String? phone,
    required String plateNumber,
    required String brand,
    required String model,
    int? year,
    String? vin,
    String? photoSourcePath,
  }) =>
      _db.createClientWithCar(
        clientName: clientName,
        phone: phone,
        plateNumber: plateNumber,
        brand: brand,
        model: model,
        year: year,
        vin: vin,
        photoSourcePath: photoSourcePath,
      );

  // Repairs
  Future<int> insertRepair(
    Repair repair, {
    List<RepairWork> works = const [],
    List<RepairPart> parts = const [],
  }) =>
      _db.insertRepair(repair, works: works, parts: parts);
  Future<List<Repair>> getRepairsByCarId(int id, {bool withDetails = false}) =>
      _db.getRepairsByCarId(id, withDetails: withDetails);
  Future<List<RepairListItem>> getRecentRepairs({
    String query = '',
    int limit = 20,
  }) =>
      _db.getRecentRepairs(query: query, limit: limit);

  // Search
  Future<SearchResult> searchClientsAndCars(String q) =>
      _db.searchClientsAndCars(q);

  Future<int> getCarRepairCount(int carId) => _db.getCarRepairCount(carId);
}
