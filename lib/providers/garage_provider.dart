import 'package:flutter/foundation.dart';

import '../database/database_helper.dart';
import '../repositories/garage_repository.dart';
import '../services/car_database_service.dart';

/// Provider-слой для доступа к репозиторию из UI.
class GarageProvider extends ChangeNotifier {
  GarageProvider() : repo = GarageRepository(DatabaseHelper.instance);

  final GarageRepository repo;
  bool _initialized = false;
  bool get initialized => _initialized;

  Future<void> init() async {
    if (_initialized) return;
    await Future.wait([
      CarDatabaseService.instance.load(),
      repo.seedDemoDataIfEmpty(),
    ]);
    _initialized = true;
    notifyListeners();
  }

  void refresh() => notifyListeners();
}
