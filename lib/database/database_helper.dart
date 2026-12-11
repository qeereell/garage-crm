import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../models/car.dart';
import '../models/car_suggestion.dart';
import '../models/client.dart';
import '../models/repair.dart';
import '../models/car_summary.dart';
import '../models/repair_list_item.dart';
import '../models/repair_part.dart';
import '../models/repair_work.dart';
import '../models/search_result.dart';
import '../utils/car_photo_storage.dart';
import '../utils/plate_number_parser.dart';

/// SQLite-слой для CRM автосервиса.
///
/// На Windows/Linux/macOS использует `sqflite_common_ffi`,
/// на Android/iOS — обычный `sqflite` через тот же API.
class DatabaseHelper {
  DatabaseHelper._();
  DatabaseHelper.training() : _overridePath = inMemoryDatabasePath;
  static final DatabaseHelper instance = DatabaseHelper._();

  static const _dbName = 'garage_crm.db';
  static const _dbVersion = 7;

  Database? _db;
  Future<Database>? _opening;
  bool _restoring = false;
  String? _overridePath;

  /// Вызвать один раз при старте приложения (до первого обращения к БД).
  static Future<void> initialize() async {
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }
  }

  /// Для тестов: открыть БД по заданному пути (например `inMemoryDatabasePath`).
  Future<void> openForTesting(String path) async {
    await close();
    _overridePath = path;
    _db = await _open();
  }

  Future<Database> get database async {
    final existing = _db;
    if (existing != null) return existing;
    return _opening ??= _open()
        .then((db) {
          _db = db;
          return db;
        })
        .whenComplete(() => _opening = null);
  }

  Future<Database> _open() async {
    final chosenDirectory = Platform.isWindows
        ? Platform.environment['GARAGE_CRM_DATA_DIR']
        : null;
    final String path;
    if (_overridePath != null) {
      path = _overridePath!;
    } else if (chosenDirectory != null && chosenDirectory.trim().isNotEmpty) {
      final directory = Directory(chosenDirectory).absolute;
      await directory.create(recursive: true);
      path = p.join(directory.path, _dbName);
    } else {
      path = p.join((await getApplicationDocumentsDirectory()).path, _dbName);
    }
    return _openAt(path);
  }

  Future<Database> _openAt(String path, {bool automaticBackup = true}) {
    return openDatabase(
      path,
      singleInstance: path != inMemoryDatabasePath,
      version: _dbVersion,
      onConfigure: (db) async {
        final version = await db.getVersion();
        if (version > 0 &&
            version < _dbVersion &&
            path != inMemoryDatabasePath &&
            automaticBackup) {
          final stamp = DateTime.now().toUtc().microsecondsSinceEpoch;
          await db.execute('VACUUM INTO ?', [
            '$path.before-v$_dbVersion-$stamp.db',
          ]);
        }
        await db.execute(
          'PRAGMA foreign_keys = ${version > 0 && version < 6 ? 'OFF' : 'ON'}',
        );
      },
      onOpen: (db) => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
  }

  Future<void> createBackup(String destination) async {
    final db = await database;
    final target = File(destination).absolute;
    if (await target.exists()) {
      throw StateError('Выберите новое имя файла копии');
    }
    final stage = await target.parent.createTemp('.garage-backup-');
    try {
      final snapshot = File(p.join(stage.path, _dbName));
      await db.execute('VACUUM INTO ?', [snapshot.path]);
      final verified = await _validateBackup(snapshot.path);
      await verified.close();
      if (await target.exists()) throw StateError('Файл копии уже существует');
      await snapshot.rename(target.path);
    } finally {
      await stage.delete(recursive: true);
    }
  }

  Future<void> restoreBackup(String source) async {
    if (_restoring) throw StateError('Восстановление уже выполняется');
    _restoring = true;
    try {
      await _restoreBackup(source);
    } finally {
      _restoring = false;
    }
  }

  Future<void> _restoreBackup(String source) async {
    final db = await database;
    if (p.equals(p.absolute(source), p.absolute(db.path))) {
      throw StateError('Выберите отдельный файл резервной копии');
    }
    final sourceDb = await _validateBackup(source);
    final stage = await Directory.systemTemp.createTemp('garage-restore-');
    final path = p.join(stage.path, _dbName);
    try {
      await sourceDb.execute('VACUUM INTO ?', [path]);
      await sourceDb.close();
      final migrated = await _openAt(path, automaticBackup: false);
      await migrated.close();
      const tables = [
        'clients',
        'cars',
        'repairs',
        'repair_works',
        'repair_parts',
        'payments',
      ];
      await db.transaction((transaction) async {
        await transaction.execute('ATTACH DATABASE ? AS restored', [path]);
        for (final table in tables.reversed) {
          await transaction.delete('main.$table');
        }
        for (final table in tables) {
          // Use explicit column names to match upgraded databases whose column
          // insertion order differs from the current create statement.
          final info = await transaction.rawQuery(
            'PRAGMA main.table_info($table)',
          );
          final columns = info
              .map((column) => '"${column['name']}"')
              .join(', ');
          await transaction.execute(
            'INSERT INTO main.$table ($columns) '
            'SELECT $columns FROM restored.$table',
          );
        }
        await transaction.execute('DELETE FROM main.sqlite_sequence');
        await transaction.execute(
          'INSERT INTO main.sqlite_sequence '
          'SELECT * FROM restored.sqlite_sequence',
        );
        if ((await transaction.rawQuery(
          'PRAGMA main.foreign_key_check',
        )).isNotEmpty) {
          throw StateError('Связи в копии базы повреждены');
        }
      });
    } finally {
      if (sourceDb.isOpen) await sourceDb.close();
      final databases = await db.rawQuery('PRAGMA database_list');
      if (databases.any((row) => row['name'] == 'restored')) {
        await db.execute('DETACH DATABASE restored');
      }
      await stage.delete(recursive: true);
    }
  }

  Future<Database> _validateBackup(String path) async {
    final copy = await openDatabase(
      path,
      readOnly: true,
      singleInstance: false,
    );
    try {
      final version = await copy.getVersion();
      final integrity = await copy.rawQuery('PRAGMA quick_check');
      final tables = await copy.query(
        'sqlite_master',
        columns: ['name'],
        where: "type = 'table'",
      );
      final names = tables.map((row) => row['name']).toSet();
      if (version < 1 ||
          version > _dbVersion ||
          integrity.length != 1 ||
          integrity.single.values.single != 'ok' ||
          (await copy.rawQuery('PRAGMA foreign_key_check')).isNotEmpty ||
          !names.containsAll([
            'clients',
            'cars',
            'repairs',
            'repair_works',
            'repair_parts',
          ])) {
        throw StateError('Файл не является совместимой копией «Гараж CRM»');
      }
      return copy;
    } catch (_) {
      await copy.close();
      rethrow;
    }
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await _recalculateAllRepairs(db);
    }
    if (oldVersion < 3) {
      await db.execute('ALTER TABLE cars ADD COLUMN image_path TEXT');
    }
    if (oldVersion < 4) {
      // SQLite запрещает ADD COLUMN с неконстантным DEFAULT (datetime('now')).
      await _addColumnIfMissing(db, 'cars', 'created_at', 'TEXT');
      await _addColumnIfMissing(db, 'repairs', 'created_at', 'TEXT');
      await db.execute(
        "UPDATE cars SET created_at = datetime('now') WHERE created_at IS NULL",
      );
      await db.execute(
        "UPDATE repairs SET created_at = datetime('now') WHERE created_at IS NULL",
      );
      await db.execute(
        'CREATE UNIQUE INDEX IF NOT EXISTS idx_cars_plate_unique '
        'ON cars (plate_number COLLATE NOCASE)',
      );
    }
    if (oldVersion < 5) {
      await _addColumnIfMissing(db, 'cars', 'brand_id', 'TEXT');
    }
    if (oldVersion < 6) {
      // Rebuild outside FK enforcement to preserve the child repair rows.
      // sqflite runs this callback in an upgrade transaction.
      await _createCarsTable(db, 'cars_v6');
      await db.execute(
        'INSERT INTO cars_v6 SELECT id, client_id, plate_number, '
        'vin, brand, model, brand_id, year, image_path, created_at FROM cars',
      );
      await db.execute('DROP TABLE cars');
      await db.execute('ALTER TABLE cars_v6 RENAME TO cars');
      await db.execute('CREATE INDEX idx_cars_client_id ON cars (client_id)');
      final cars = await db.query('cars', columns: ['id', 'plate_number']);
      final occupied = cars.map((row) => row['plate_number'] as String).toSet();
      for (final car in cars) {
        final plate = car['plate_number'] as String;
        final key =
            PlateNumberParser.fullPlate(plate) ??
            PlateNumberParser.legacyBase(plate);
        if (key == null || !occupied.add(key)) continue;
        await db.update(
          'cars',
          {'plate_number': key},
          where: 'id = ?',
          whereArgs: [car['id']],
        );
        occupied.remove(plate);
      }
      await _createOrderIndex(db);
      if ((await db.rawQuery('PRAGMA foreign_key_check')).isNotEmpty) {
        throw StateError('Обнаружены несвязанные записи при обновлении базы');
      }
    }
    if (oldVersion < 7) await _createPaymentsTable(db);
  }

  Future<void> _createPaymentsTable(Database db) async {
    await db.execute('''
      CREATE TABLE payments (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        repair_id INTEGER NOT NULL REFERENCES repairs(id) ON DELETE CASCADE,
        paid_on TEXT NOT NULL,
        amount_minor INTEGER NOT NULL CHECK(amount_minor > 0),
        request_id TEXT NOT NULL UNIQUE
      )
    ''');
    await db.execute('CREATE INDEX idx_payments_date ON payments(paid_on)');
    await db.execute('CREATE INDEX idx_payments_repair ON payments(repair_id)');
  }

  Future<void> _createOrderIndex(Database db) async {
    await db.execute('ALTER TABLE repairs ADD COLUMN request_id TEXT');
    await db.execute(
      'CREATE UNIQUE INDEX idx_repairs_request '
      'ON repairs(request_id) WHERE request_id IS NOT NULL',
    );
    await db.execute(
      'CREATE INDEX idx_repairs_date ON repairs(date DESC, id DESC)',
    );
  }

  Future<void> _createCarsTable(Database db, String name) => db.execute('''
      CREATE TABLE $name (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        client_id INTEGER,
        plate_number TEXT NOT NULL UNIQUE,
        vin TEXT,
        brand TEXT NOT NULL,
        model TEXT NOT NULL,
        brand_id TEXT,
        year INTEGER,
        image_path TEXT,
        created_at TEXT NOT NULL DEFAULT (datetime('now')),
        FOREIGN KEY (client_id) REFERENCES clients (id) ON DELETE CASCADE
      )
    ''');

  Future<void> _addColumnIfMissing(
    Database db,
    String table,
    String column,
    String type,
  ) async {
    final info = await db.rawQuery('PRAGMA table_info($table)');
    final exists = info.any((row) => row['name'] == column);
    if (!exists) {
      await db.execute('ALTER TABLE $table ADD COLUMN $column $type');
    }
  }

  /// Пересчёт total_earned для всех ремонтов (после смены формулы).
  Future<void> _recalculateAllRepairs(Database db) async {
    final rows = await db.query('repairs', columns: ['id']);
    for (final row in rows) {
      final repairId = row['id'] as int;
      await _recalculateTotalEarnedTxn(db, repairId);
    }
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE clients (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        phone TEXT,
        notes TEXT,
        created_at TEXT NOT NULL DEFAULT (datetime('now'))
      )
    ''');

    await _createCarsTable(db, 'cars');

    await db.execute('''
      CREATE TABLE repairs (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        car_id INTEGER NOT NULL,
        date TEXT NOT NULL,
        mileage INTEGER,
        total_earned REAL NOT NULL DEFAULT 0,
        notes TEXT,
        created_at TEXT NOT NULL DEFAULT (datetime('now')),
        FOREIGN KEY (car_id) REFERENCES cars (id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE repair_works (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        repair_id INTEGER NOT NULL,
        description TEXT NOT NULL,
        price REAL NOT NULL DEFAULT 0,
        FOREIGN KEY (repair_id) REFERENCES repairs (id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE repair_parts (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        repair_id INTEGER NOT NULL,
        name TEXT NOT NULL,
        article_number TEXT,
        purchase_price REAL NOT NULL DEFAULT 0,
        client_price REAL NOT NULL DEFAULT 0,
        FOREIGN KEY (repair_id) REFERENCES repairs (id) ON DELETE CASCADE
      )
    ''');

    await db.execute('CREATE INDEX idx_cars_client_id ON cars (client_id)');
    await db.execute('CREATE INDEX idx_repairs_car_id ON repairs (car_id)');
    await db.execute(
      'CREATE INDEX idx_repair_works_repair_id ON repair_works (repair_id)',
    );
    await db.execute(
      'CREATE INDEX idx_repair_parts_repair_id ON repair_parts (repair_id)',
    );
    await _createOrderIndex(db);
    await _createPaymentsTable(db);
  }

  Future<void> close() async {
    final db = _db;
    if (db != null) {
      await db.close();
      _db = null;
    }
  }

  // ---------------------------------------------------------------------------
  // Clients CRUD
  // ---------------------------------------------------------------------------

  Future<int> insertClient(Client client) async {
    final db = await database;
    final map = client.toMap()..remove('id');
    map['created_at'] ??= DateTime.now().toIso8601String();
    return db.insert('clients', map);
  }

  /// Все клиенты.
  Future<List<Client>> getClients() => getAllClients();

  /// Клиент по ID.
  Future<Client?> getClientById(int id) => getClient(id);

  Future<Client?> getClient(int id) async {
    final db = await database;
    final rows = await db.query(
      'clients',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Client.fromMap(rows.first);
  }

  Future<List<Client>> getAllClients() async {
    final db = await database;
    final rows = await db.query('clients', orderBy: 'name COLLATE NOCASE ASC');
    return rows.map(Client.fromMap).toList();
  }

  Future<List<Client>> searchClients(String query) async {
    final db = await database;
    final q = '%${query.trim()}%';
    final rows = await db.query(
      'clients',
      where: 'name LIKE ? OR phone LIKE ?',
      whereArgs: [q, q],
      orderBy: 'name COLLATE NOCASE ASC',
    );
    return rows.map(Client.fromMap).toList();
  }

  Future<int> updateClient(Client client) async {
    if (client.id == null) {
      throw ArgumentError('Client.id is required for update');
    }
    final db = await database;
    return db.update(
      'clients',
      client.toMap()..remove('id'),
      where: 'id = ?',
      whereArgs: [client.id],
    );
  }

  Future<int> deleteClient(int id) async {
    final db = await database;
    return db.delete('clients', where: 'id = ?', whereArgs: [id]);
  }

  // ---------------------------------------------------------------------------
  // Cars CRUD
  // ---------------------------------------------------------------------------

  Future<int> insertCar(Car car) async {
    final db = await database;
    final map = car.toMap()..remove('id');
    map['created_at'] ??= DateTime.now().toIso8601String();
    return db.insert('cars', map);
  }

  /// Все автомобили клиента.
  Future<List<Car>> getCarsByClientId(int clientId) =>
      getCarsByClient(clientId);

  Future<Car?> getCar(int id) async {
    final db = await database;
    final rows = await db.query(
      'cars',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Car.fromMap(rows.first);
  }

  Future<List<Car>> getAllCars() async {
    final db = await database;
    final rows = await db.query(
      'cars',
      orderBy: 'brand COLLATE NOCASE ASC, model COLLATE NOCASE ASC',
    );
    return rows.map(Car.fromMap).toList();
  }

  Future<List<Car>> getCarsByClient(int clientId) async {
    final db = await database;
    final rows = await db.query(
      'cars',
      where: 'client_id = ?',
      whereArgs: [clientId],
      orderBy: 'brand COLLATE NOCASE ASC, model COLLATE NOCASE ASC',
    );
    return rows.map(Car.fromMap).toList();
  }

  Future<Car?> getCarByPlate(String plateNumber) async {
    final db = await database;
    final rows = await db.query(
      'cars',
      where: 'plate_number = ?',
      whereArgs: [plateNumber.trim()],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Car.fromMap(rows.first);
  }

  /// Поиск автомобилей по госномеру (для автодополнения).
  Future<List<CarSuggestion>> searchCarsByPlate(
    String query, {
    int limit = 12,
  }) async {
    final db = await database;
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      final rows = await db.rawQuery(
        '''
        SELECT cars.*, clients.name AS client_name, clients.phone AS client_phone
        FROM cars
        INNER JOIN clients ON clients.id = cars.client_id
        ORDER BY cars.plate_number COLLATE NOCASE ASC
        LIMIT ?
        ''',
        [limit],
      );
      return rows.map(CarSuggestion.fromMap).toList();
    }

    final rows = await db.rawQuery(
      '''
      SELECT cars.*, clients.name AS client_name, clients.phone AS client_phone
      FROM cars
      INNER JOIN clients ON clients.id = cars.client_id
      WHERE cars.plate_number LIKE ?
      ORDER BY cars.plate_number COLLATE NOCASE ASC
      LIMIT ?
      ''',
      ['%$trimmed%', limit],
    );
    return rows.map(CarSuggestion.fromMap).toList();
  }

  /// Быстрое создание клиента + авто (если госномера ещё нет в базе).
  Future<CarSuggestion> createClientWithCar({
    required String clientName,
    String? phone,
    required String plateNumber,
    required String brand,
    required String model,
    int? year,
    String? vin,
    String? photoSourcePath,
  }) async {
    final clientId = await insertClient(
      Client(
        name: clientName.trim(),
        phone: (phone == null || phone.trim().isEmpty) ? null : phone.trim(),
        createdAt: DateTime.now().toIso8601String(),
      ),
    );

    final vinText = vin?.trim();
    final carId = await insertCar(
      Car(
        clientId: clientId,
        plateNumber: plateNumber.trim().toUpperCase(),
        brand: brand.trim(),
        model: model.trim(),
        year: year,
        vin: (vinText == null || vinText.isEmpty)
            ? null
            : vinText.toUpperCase(),
      ),
    );

    var car = (await getCar(carId))!;
    if (photoSourcePath != null && photoSourcePath.isNotEmpty) {
      final savedPath = await CarPhotoStorage.saveForCar(
        carId,
        photoSourcePath,
      );
      car = car.copyWith(imagePath: savedPath);
      await updateCar(car);
    }

    return CarSuggestion(
      car: car,
      clientName: clientName.trim(),
      clientPhone: phone?.trim(),
    );
  }

  /// Карточки автомобилей клиента со статистикой ремонтов.
  Future<List<CarSummary>> getCarSummariesByClientId(int clientId) async {
    final db = await database;
    final rows = await db.rawQuery(
      '''
      SELECT
        cars.*,
        COUNT(repairs.id) AS repair_count,
        (
          SELECT r.date
          FROM repairs r
          WHERE r.car_id = cars.id
          ORDER BY r.date DESC, r.id DESC
          LIMIT 1
        ) AS last_repair_date,
        (
          SELECT GROUP_CONCAT(rw.description, ' · ')
          FROM repair_works rw
          WHERE rw.repair_id = (
            SELECT r2.id
            FROM repairs r2
            WHERE r2.car_id = cars.id
            ORDER BY r2.date DESC, r2.id DESC
            LIMIT 1
          )
        ) AS last_repair_summary
      FROM cars
      LEFT JOIN repairs ON repairs.car_id = cars.id
      WHERE cars.client_id = ?
      GROUP BY cars.id
      ORDER BY cars.plate_number COLLATE NOCASE ASC
      ''',
      [clientId],
    );
    return rows.map(CarSummary.fromMap).toList();
  }

  /// Поиск клиентов и автомобилей по имени, телефону, госномеру.
  Future<SearchResult> searchClientsAndCars(
    String query, {
    int limit = 20,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return SearchResult(
        clients: await getClients(),
        cars: await searchCarsByPlate('', limit: limit),
      );
    }

    final like = '%$trimmed%';
    final db = await database;

    final clientRows = await db.query(
      'clients',
      where: 'name LIKE ? OR phone LIKE ?',
      whereArgs: [like, like],
      orderBy: 'name COLLATE NOCASE ASC',
      limit: limit,
    );

    final carRows = await db.rawQuery(
      '''
      SELECT cars.*, clients.name AS client_name, clients.phone AS client_phone
      FROM cars
      INNER JOIN clients ON clients.id = cars.client_id
      WHERE cars.plate_number LIKE ?
         OR clients.name LIKE ?
         OR clients.phone LIKE ?
      ORDER BY cars.plate_number COLLATE NOCASE ASC
      LIMIT ?
      ''',
      [like, like, like, limit],
    );

    return SearchResult(
      clients: clientRows.map(Client.fromMap).toList(),
      cars: carRows.map(CarSuggestion.fromMap).toList(),
    );
  }

  Future<int> getClientCarCount(int clientId) async {
    final db = await database;
    final result = await db.rawQuery(
      'SELECT COUNT(*) AS cnt FROM cars WHERE client_id = ?',
      [clientId],
    );
    return (result.first['cnt'] as num).toInt();
  }

  static String _searchGlob(String text) {
    final escaped = text.split('').map((character) {
      if ('[?*'.contains(character)) return '[$character]';
      final upper = character.toUpperCase();
      final lower = character.toLowerCase();
      return upper == lower ? character : '[$upper$lower]';
    }).join();
    return '*$escaped*';
  }

  static const _phoneKey =
      "replace(replace(replace(replace(replace(phone, ' ', ''), "
      "'+', ''), '(', ''), ')', ''), '-', '')";

  Future<SearchResult> searchDesktop(
    String query, {
    int limit = 12,
    int offset = 0,
  }) async {
    final db = await database;
    final input = query.trim();
    final plate = PlateNumberParser.plateSearchKey(input);
    final exact = PlateNumberParser.fullPlate(input);
    if (exact != null) {
      final cars = await db.rawQuery(
        '''
        SELECT cars.*, clients.name AS client_name, clients.phone AS client_phone
        FROM cars LEFT JOIN clients ON clients.id = cars.client_id
        WHERE cars.plate_number IN (?, ?)
        ORDER BY cars.plate_number = ? DESC LIMIT ? OFFSET ?
      ''',
        [exact, PlateNumberParser.legacyBase(exact)!, exact, limit, offset],
      );
      return SearchResult(
        clients: const [],
        cars: cars.map(CarSuggestion.fromMap).toList(),
      );
    }
    final words = _searchGlob(input);
    // Keep an unrelated plate/brand query from matching the digits of a phone.
    final phone = RegExp(r'^\+?[0-9() .-]+$').hasMatch(input)
        ? input.replaceAll(RegExp(r'[^0-9]'), '')
        : '';
    final phoneTail =
        phone.length == 11 && (phone.startsWith('7') || phone.startsWith('8'))
        ? phone.substring(1)
        : phone;
    final clients = await db.rawQuery(
      '''
      SELECT * FROM clients
      WHERE name GLOB ? OR (? <> '' AND $_phoneKey LIKE ?)
      ORDER BY name, id LIMIT ? OFFSET ?
    ''',
      [words, phoneTail, '%$phoneTail%', limit, offset],
    );
    final cars = await db.rawQuery(
      '''
      SELECT cars.*, clients.name AS client_name, clients.phone AS client_phone
      FROM cars LEFT JOIN clients ON clients.id = cars.client_id
      WHERE cars.plate_number GLOB ? OR (cars.brand || ' ' || cars.model) GLOB ?
      ORDER BY cars.plate_number = ? DESC, cars.plate_number, cars.id
      LIMIT ? OFFSET ?
    ''',
      [_searchGlob(plate.isEmpty ? input : plate), words, plate, limit, offset],
    );
    return SearchResult(
      clients: clients.map(Client.fromMap).toList(),
      cars: cars.map(CarSuggestion.fromMap).toList(),
    );
  }

  Future<int> getCarRepairCount(int carId) async {
    final db = await database;
    final result = await db.rawQuery(
      'SELECT COUNT(*) AS cnt FROM repairs WHERE car_id = ?',
      [carId],
    );
    return (result.first['cnt'] as num).toInt();
  }

  Future<int> updateCar(Car car) async {
    if (car.id == null) {
      throw ArgumentError('Car.id is required for update');
    }
    final db = await database;
    return db.update(
      'cars',
      car.toMap()..remove('id'),
      where: 'id = ?',
      whereArgs: [car.id],
    );
  }

  Future<int> deleteCar(int id) async {
    final db = await database;
    return db.delete('cars', where: 'id = ?', whereArgs: [id]);
  }

  // ---------------------------------------------------------------------------
  // Repairs CRUD (+ works / parts)
  //
  // total_earned = сумма price работ + Σ(client_price − purchase_price) запчастей.
  // Пересчитывается при любом сохранении ремонта.
  // ---------------------------------------------------------------------------

  /// Вставляет ремонт вместе с работами и запчастями.
  /// `total_earned` пересчитывается автоматически.
  Future<int> insertRepair(
    Repair repair, {
    List<RepairWork> works = const [],
    List<RepairPart> parts = const [],
  }) async {
    final db = await database;
    return db.transaction((txn) => _insertRepair(txn, repair, works, parts));
  }

  Future<int> _insertRepair(
    DatabaseExecutor txn,
    Repair repair,
    List<RepairWork> works,
    List<RepairPart> parts, {
    String? requestId,
  }) async {
    final total = Repair.calculateTotalEarned(works: works, parts: parts);
    final repairMap = repair.copyWith(totalEarned: total).toMap()..remove('id');
    repairMap['created_at'] ??= DateTime.now().toIso8601String();
    repairMap['request_id'] = requestId;
    final repairId = await txn.insert('repairs', repairMap);

    for (final work in works) {
      await txn.insert(
        'repair_works',
        work.copyWith(repairId: repairId).toMap()..remove('id'),
      );
    }
    for (final part in parts) {
      await txn.insert(
        'repair_parts',
        part.copyWith(repairId: repairId).toMap()..remove('id'),
      );
    }
    return repairId;
  }

  Future<int> saveDesktopOrder({
    required String requestId,
    required Car car,
    Client? newClient,
    required Repair repair,
    required List<RepairWork> works,
    List<RepairPart> parts = const [],
  }) async {
    final plate = PlateNumberParser.desktopPlate(car.plateNumber);
    if (plate == null || works.isEmpty || requestId.isEmpty) {
      throw ArgumentError('Укажите госномер и выполненные работы');
    }
    final db = await database;
    return db.transaction((txn) async {
      final saved = await txn.query(
        'repairs',
        columns: ['id'],
        where: 'request_id = ?',
        whereArgs: [requestId],
      );
      if (saved.isNotEmpty) return saved.single['id'] as int;
      final matching = await txn.query(
        'cars',
        where: 'plate_number = ?',
        whereArgs: [plate],
      );
      final selected = car.id == null
          ? const <Map<String, Object?>>[]
          : await txn.query('cars', where: 'id = ?', whereArgs: [car.id]);
      final old = selected.isEmpty ? null : Car.fromMap(selected.single);
      if (car.id != null && old == null) {
        throw StateError('Карточка автомобиля больше недоступна');
      }
      if (matching.isNotEmpty && matching.single['id'] != car.id) {
        throw StateError('Этот номер уже есть. Выберите машину из поиска');
      }
      if (old != null) {
        final storedPlate = PlateNumberParser.plateSearchKey(old.plateNumber);
        final addsRegion =
            PlateNumberParser.fullPlate(plate) != null &&
            PlateNumberParser.legacyBase(plate) == storedPlate;
        if (storedPlate != plate && !addsRegion) {
          throw StateError('Номер не соответствует выбранной машине');
        }
      }
      final clientId = newClient == null
          ? car.clientId ?? old?.clientId
          : await txn.insert('clients', newClient.toMap()..remove('id'));
      final int carId;
      if (old == null) {
        final values = car.toMap()..remove('id');
        values['plate_number'] = plate;
        values['client_id'] = clientId;
        values['created_at'] ??= DateTime.now().toIso8601String();
        carId = await txn.insert('cars', values);
      } else {
        carId = old.id!;
        await txn.update(
          'cars',
          {'plate_number': plate, 'client_id': clientId},
          where: 'id = ?',
          whereArgs: [carId],
        );
      }
      final repairId = await _insertRepair(
        txn,
        repair.copyWith(carId: carId),
        works,
        parts,
        requestId: requestId,
      );
      return repairId;
    });
  }

  Future<Repair?> getLastRepair(int carId) async {
    final db = await database;
    final rows = await db.query(
      'repairs',
      columns: ['id'],
      where: 'car_id = ?',
      whereArgs: [carId],
      orderBy: 'date DESC, id DESC',
      limit: 1,
    );
    return rows.isEmpty ? null : getRepair(rows.single['id'] as int);
  }

  /// Обновляет ремонт: заменяет работы/запчасти и пересчитывает `total_earned`.
  Future<void> updateRepair(
    Repair repair, {
    List<RepairWork>? works,
    List<RepairPart>? parts,
  }) async {
    if (repair.id == null) {
      throw ArgumentError('Repair.id is required for update');
    }
    final db = await database;
    await db.transaction((txn) async {
      final repairId = repair.id!;

      List<RepairWork> nextWorks = works ?? [];
      List<RepairPart> nextParts = parts ?? [];

      if (works != null) {
        await txn.delete(
          'repair_works',
          where: 'repair_id = ?',
          whereArgs: [repairId],
        );
        for (final work in works) {
          await txn.insert(
            'repair_works',
            work.copyWith(repairId: repairId).toMap()..remove('id'),
          );
        }
      } else {
        nextWorks = await _getWorksTxn(txn, repairId);
      }

      if (parts != null) {
        await txn.delete(
          'repair_parts',
          where: 'repair_id = ?',
          whereArgs: [repairId],
        );
        for (final part in parts) {
          await txn.insert(
            'repair_parts',
            part.copyWith(repairId: repairId).toMap()..remove('id'),
          );
        }
      } else {
        nextParts = await _getPartsTxn(txn, repairId);
      }

      final total = Repair.calculateTotalEarned(
        works: nextWorks,
        parts: nextParts,
      );

      await txn.update(
        'repairs',
        repair.copyWith(totalEarned: total).toMap()..remove('id'),
        where: 'id = ?',
        whereArgs: [repairId],
      );
    });
  }

  Future<Repair?> getRepair(int id, {bool withDetails = true}) async {
    final db = await database;
    final rows = await db.query(
      'repairs',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;

    var repair = Repair.fromMap(rows.first);
    if (withDetails) {
      final works = await getRepairWorks(id);
      final parts = await getRepairParts(id);
      repair = repair.copyWith(works: works, parts: parts);
    }
    return repair;
  }

  Future<List<Repair>> getAllRepairs({bool withDetails = false}) async {
    final db = await database;
    final rows = await db.query('repairs', orderBy: 'date DESC, id DESC');
    return _mapRepairs(rows, withDetails: withDetails);
  }

  Future<List<Repair>> getRepairsByCar(
    int carId, {
    bool withDetails = false,
  }) async {
    final db = await database;
    final rows = await db.query(
      'repairs',
      where: 'car_id = ?',
      whereArgs: [carId],
      orderBy: 'date DESC, id DESC',
    );
    return _mapRepairs(rows, withDetails: withDetails);
  }

  Future<List<Repair>> getRepairsByCarId(
    int carId, {
    bool withDetails = false,
  }) => getRepairsByCar(carId, withDetails: withDetails);

  Future<List<Repair>> getRepairsByClient(
    int clientId, {
    bool withDetails = false,
  }) async {
    final db = await database;
    final rows = await db.rawQuery(
      '''
      SELECT r.*
      FROM repairs r
      INNER JOIN cars c ON c.id = r.car_id
      WHERE c.client_id = ?
      ORDER BY r.date DESC, r.id DESC
      ''',
      [clientId],
    );
    return _mapRepairs(rows, withDetails: withDetails);
  }

  /// Последние ремонты для главного экрана.
  /// Поиск по госномеру и имени клиента (пустой [query] — без фильтра).
  Future<List<RepairListItem>> getRecentRepairs({
    String query = '',
    int limit = 20,
    int offset = 0,
    int? carId,
    int? repairId,
    String? fromDate,
    String? beforeDate,
  }) async {
    final db = await database;
    final trimmed = query.trim();
    final glob = _searchGlob(trimmed);
    final exact = PlateNumberParser.fullPlate(trimmed);
    final platePredicate = exact == null
        ? 'cars.plate_number GLOB ?'
        : 'cars.plate_number = ?';
    final queryPredicate = trimmed.isEmpty
        ? '1'
        : exact != null
        ? platePredicate
        : '($platePredicate OR (cars.brand || \' \' || cars.model) GLOB ? '
              'OR clients.name GLOB ? OR clients.phone GLOB ?)';

    final rows = await db.rawQuery(
      '''
      SELECT
        r.id,
        r.car_id,
        r.date,
        r.total_earned,
        cars.plate_number,
        cars.brand,
        cars.model,
        clients.id AS client_id,
        clients.name AS client_name,
        clients.phone AS client_phone,
        (
          SELECT GROUP_CONCAT(rw.description, ' · ')
          FROM repair_works rw
          WHERE rw.repair_id = r.id
        ) AS works_summary,
        (SELECT SUM(price) FROM repair_works WHERE repair_id = r.id) AS work_total
      FROM repairs r
      INNER JOIN cars ON cars.id = r.car_id
      LEFT JOIN clients ON clients.id = cars.client_id
      WHERE (? = 0 OR r.car_id = ?) AND r.date >= ? AND r.date < ? AND $queryPredicate
        ${repairId == null ? '' : 'AND r.id = ?'}
      ORDER BY r.date DESC, r.id DESC
      LIMIT ? OFFSET ?
      ''',
      [
        carId ?? 0,
        carId ?? 0,
        fromDate ?? '',
        beforeDate ?? '9999',
        ?exact,
        if (exact == null && trimmed.isNotEmpty) ...[
          _searchGlob(PlateNumberParser.plateSearchKey(trimmed)),
          glob,
          glob,
          glob,
        ],
        ?repairId,
        limit,
        offset,
      ],
    );

    return rows.map(RepairListItem.fromMap).toList();
  }

  Future<Map<String, double>> workTotalsByDate(
    String fromDate,
    String beforeDate,
  ) => _totalsByDate(fromDate, beforeDate, includeParts: false);

  Future<Map<String, double>> orderTotalsByDate(
    String fromDate,
    String beforeDate,
  ) => _totalsByDate(fromDate, beforeDate, includeParts: true);

  Future<Map<String, double>> _totalsByDate(
    String fromDate,
    String beforeDate, {
    required bool includeParts,
  }) async {
    final db = await database;
    final rows = await db.rawQuery(
      '''
      SELECT substr(r.date, 1, 10) AS work_day,
        SUM(
          COALESCE((SELECT SUM(price) FROM repair_works WHERE repair_id = r.id), 0)
          + CASE WHEN ? THEN COALESCE(
            (SELECT SUM(client_price) FROM repair_parts WHERE repair_id = r.id), 0
          ) ELSE 0 END
        ) AS total
      FROM repairs r
      WHERE r.date >= ? AND r.date < ?
      GROUP BY work_day ORDER BY work_day
    ''',
      [includeParts ? 1 : 0, fromDate, beforeDate],
    );
    return {
      for (final row in rows)
        row['work_day'] as String: (row['total'] as num).toDouble(),
    };
  }

  Future<Map<String, double>> paymentTotalsByDate(
    String fromDate,
    String beforeDate,
  ) async {
    final db = await database;
    final rows = await db.rawQuery(
      '''
      SELECT paid_on, SUM(amount_minor) AS total FROM payments
      WHERE paid_on >= ? AND paid_on < ?
      GROUP BY paid_on ORDER BY paid_on
    ''',
      [fromDate, beforeDate],
    );
    return {
      for (final row in rows)
        row['paid_on'] as String: (row['total'] as num) / 100,
    };
  }

  Future<List<({String date, double amount})>> getPayments(int repairId) async {
    final db = await database;
    final rows = await db.query(
      'payments',
      columns: ['paid_on', 'amount_minor'],
      where: 'repair_id = ?',
      whereArgs: [repairId],
      orderBy: 'paid_on DESC, id DESC',
    );
    return rows
        .map(
          (row) => (
            date: row['paid_on'] as String,
            amount: (row['amount_minor'] as num) / 100,
          ),
        )
        .toList();
  }

  Future<void> recordPayment({
    required int repairId,
    required String date,
    required int amountMinor,
    required String requestId,
  }) async {
    if (amountMinor <= 0 || requestId.isEmpty) {
      throw ArgumentError('Укажите сумму оплаты');
    }
    final db = await database;
    await db.rawInsert(
      '''
      INSERT INTO payments (repair_id, paid_on, amount_minor, request_id)
      VALUES (?, ?, ?, ?) ON CONFLICT(request_id) DO NOTHING
    ''',
      [repairId, date, amountMinor, requestId],
    );
  }

  Future<List<String>> suggestWorks(String query) async {
    final db = await database;
    final rows = await db.rawQuery(
      '''
      SELECT description, COUNT(*) AS uses FROM repair_works
      WHERE description GLOB ? AND length(trim(description)) > 0
      GROUP BY description
      ORDER BY uses DESC, MAX(id) DESC LIMIT 8
    ''',
      [_searchGlob(query.trim())],
    );
    return rows.map((row) => row['description'] as String).toList();
  }

  Future<int> deleteRepair(int id) async {
    final db = await database;
    return db.delete('repairs', where: 'id = ?', whereArgs: [id]);
  }

  // ---------------------------------------------------------------------------
  // Repair works CRUD (пересчёт total_earned после изменений)
  // ---------------------------------------------------------------------------

  Future<int> insertRepairWork(RepairWork work) async {
    final db = await database;
    return db.transaction((txn) async {
      final id = await txn.insert('repair_works', work.toMap()..remove('id'));
      await _recalculateTotalEarnedTxn(txn, work.repairId);
      return id;
    });
  }

  Future<List<RepairWork>> getRepairWorks(int repairId) async {
    final db = await database;
    final rows = await db.query(
      'repair_works',
      where: 'repair_id = ?',
      whereArgs: [repairId],
      orderBy: 'id ASC',
    );
    return rows.map(RepairWork.fromMap).toList();
  }

  Future<int> updateRepairWork(RepairWork work) async {
    if (work.id == null) {
      throw ArgumentError('RepairWork.id is required for update');
    }
    final db = await database;
    return db.transaction((txn) async {
      final count = await txn.update(
        'repair_works',
        work.toMap()..remove('id'),
        where: 'id = ?',
        whereArgs: [work.id],
      );
      await _recalculateTotalEarnedTxn(txn, work.repairId);
      return count;
    });
  }

  Future<int> deleteRepairWork(int id) async {
    final db = await database;
    return db.transaction((txn) async {
      final rows = await txn.query(
        'repair_works',
        columns: ['repair_id'],
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      if (rows.isEmpty) return 0;
      final repairId = rows.first['repair_id'] as int;
      final count = await txn.delete(
        'repair_works',
        where: 'id = ?',
        whereArgs: [id],
      );
      await _recalculateTotalEarnedTxn(txn, repairId);
      return count;
    });
  }

  // ---------------------------------------------------------------------------
  // Repair parts CRUD (пересчёт total_earned после изменений)
  // ---------------------------------------------------------------------------

  Future<int> insertRepairPart(RepairPart part) async {
    final db = await database;
    return db.transaction((txn) async {
      final id = await txn.insert('repair_parts', part.toMap()..remove('id'));
      await _recalculateTotalEarnedTxn(txn, part.repairId);
      return id;
    });
  }

  Future<List<RepairPart>> getRepairParts(int repairId) async {
    final db = await database;
    final rows = await db.query(
      'repair_parts',
      where: 'repair_id = ?',
      whereArgs: [repairId],
      orderBy: 'id ASC',
    );
    return rows.map(RepairPart.fromMap).toList();
  }

  Future<int> updateRepairPart(RepairPart part) async {
    if (part.id == null) {
      throw ArgumentError('RepairPart.id is required for update');
    }
    final db = await database;
    return db.transaction((txn) async {
      final count = await txn.update(
        'repair_parts',
        part.toMap()..remove('id'),
        where: 'id = ?',
        whereArgs: [part.id],
      );
      await _recalculateTotalEarnedTxn(txn, part.repairId);
      return count;
    });
  }

  Future<int> deleteRepairPart(int id) async {
    final db = await database;
    return db.transaction((txn) async {
      final rows = await txn.query(
        'repair_parts',
        columns: ['repair_id'],
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      if (rows.isEmpty) return 0;
      final repairId = rows.first['repair_id'] as int;
      final count = await txn.delete(
        'repair_parts',
        where: 'id = ?',
        whereArgs: [id],
      );
      await _recalculateTotalEarnedTxn(txn, repairId);
      return count;
    });
  }

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  Future<List<Repair>> _mapRepairs(
    List<Map<String, Object?>> rows, {
    required bool withDetails,
  }) async {
    final repairs = rows.map(Repair.fromMap).toList();
    if (!withDetails) return repairs;

    final result = <Repair>[];
    for (final repair in repairs) {
      final id = repair.id!;
      final works = await getRepairWorks(id);
      final parts = await getRepairParts(id);
      result.add(repair.copyWith(works: works, parts: parts));
    }
    return result;
  }

  Future<List<RepairWork>> _getWorksTxn(Transaction txn, int repairId) async {
    final rows = await txn.query(
      'repair_works',
      where: 'repair_id = ?',
      whereArgs: [repairId],
    );
    return rows.map(RepairWork.fromMap).toList();
  }

  Future<List<RepairPart>> _getPartsTxn(Transaction txn, int repairId) async {
    final rows = await txn.query(
      'repair_parts',
      where: 'repair_id = ?',
      whereArgs: [repairId],
    );
    return rows.map(RepairPart.fromMap).toList();
  }

  /// Пересчёт: Σ(repair_works.price) + Σ(repair_parts.client_price − purchase_price).
  /// Считается одним SQL-запросом без загрузки всех строк в Dart.
  Future<void> _recalculateTotalEarnedTxn(
    DatabaseExecutor txn,
    int repairId,
  ) async {
    final rows = await txn.rawQuery(
      '''
      SELECT
        COALESCE((SELECT SUM(price) FROM repair_works WHERE repair_id = ?), 0)
        + COALESCE((
            SELECT SUM(client_price - purchase_price)
            FROM repair_parts WHERE repair_id = ?
          ), 0) AS total
      ''',
      [repairId, repairId],
    );
    final total = (rows.first['total'] as num?)?.toDouble() ?? 0.0;
    await txn.update(
      'repairs',
      {'total_earned': total},
      where: 'id = ?',
      whereArgs: [repairId],
    );
  }

  /// Явный пересчёт (на случай ручного вызова).
  Future<double> recalculateTotalEarned(int repairId) async {
    final db = await database;
    return db.transaction((txn) async {
      await _recalculateTotalEarnedTxn(txn, repairId);
      final rows = await txn.query(
        'repairs',
        columns: ['total_earned'],
        where: 'id = ?',
        whereArgs: [repairId],
        limit: 1,
      );
      return (rows.first['total_earned'] as num).toDouble();
    });
  }

  /// Заполнить БД демо-данными (если ещё пусто).
  Future<bool> seedDemoData() async {
    final existing = await getClients();
    if (existing.isNotEmpty) return false;
    final db = await database;
    if ((await db.query('cars', columns: ['id'], limit: 1)).isNotEmpty) {
      return false;
    }

    final ivanovId = await insertClient(
      Client(
        name: 'Иванов Иван Иванович',
        phone: '+7 (999) 123-45-67',
        notes: 'Постоянный клиент',
        createdAt: DateTime.now().toIso8601String(),
      ),
    );
    final petrovId = await insertClient(
      Client(
        name: 'Петров Петр Петрович',
        phone: '+7 (999) 987-65-43',
        createdAt: DateTime.now().toIso8601String(),
      ),
    );

    final vestaId = await insertCar(
      Car(
        clientId: ivanovId,
        plateNumber: 'А111АА',
        brand: 'Lada',
        model: 'Vesta',
        year: 2020,
      ),
    );
    final camryId = await insertCar(
      Car(
        clientId: ivanovId,
        plateNumber: 'В222ВВ',
        brand: 'Toyota',
        model: 'Camry',
        year: 2018,
      ),
    );
    final solarisId = await insertCar(
      Car(
        clientId: petrovId,
        plateNumber: 'С333СС',
        brand: 'Hyundai',
        model: 'Solaris',
        year: 2019,
      ),
    );

    await _seedRepairsForCar(vestaId, [
      _DemoRepair(
        date: '2026-06-10',
        mileage: 85000,
        works: [('Замена масла', 1500.0), ('Диагностика', 800.0)],
        parts: [('Масло 5W-40', 900.0, 1400.0), ('Фильтр', 300.0, 500.0)],
      ),
      _DemoRepair(
        date: '2026-05-02',
        mileage: 82000,
        works: [('Замена колодок', 2500.0)],
        parts: [('Колодки передние', 2200.0, 3200.0)],
      ),
      _DemoRepair(
        date: '2026-03-15',
        mileage: 79000,
        works: [('Сход-развал', 2000.0)],
        parts: [],
      ),
    ]);

    await _seedRepairsForCar(camryId, [
      _DemoRepair(
        date: '2026-07-01',
        mileage: 120000,
        works: [('Замена свечей', 1800.0)],
        parts: [('Свечи NGK', 2400.0, 3600.0)],
      ),
      _DemoRepair(
        date: '2026-04-20',
        mileage: 117000,
        works: [('ТО', 3500.0)],
        parts: [('Масло', 1800.0, 2800.0), ('Фильтр масляный', 400.0, 700.0)],
      ),
    ]);

    await _seedRepairsForCar(solarisId, [
      _DemoRepair(
        date: '2026-06-28',
        mileage: 65000,
        works: [('Замена колодок', 2000.0)],
        parts: [('Колодки', 1800.0, 2800.0)],
      ),
      _DemoRepair(
        date: '2026-02-10',
        mileage: 61000,
        works: [('Замена масла', 1200.0)],
        parts: [('Масло', 800.0, 1200.0)],
      ),
      _DemoRepair(
        date: '2025-11-05',
        mileage: 58000,
        works: [('Диагностика подвески', 1000.0)],
        parts: [],
      ),
    ]);

    return true;
  }

  Future<void> _seedRepairsForCar(int carId, List<_DemoRepair> repairs) async {
    for (final demo in repairs) {
      await insertRepair(
        Repair(carId: carId, date: demo.date, mileage: demo.mileage),
        works: demo.works
            .map((w) => RepairWork(repairId: 0, description: w.$1, price: w.$2))
            .toList(),
        parts: demo.parts
            .map(
              (p) => RepairPart(
                repairId: 0,
                name: p.$1,
                purchasePrice: p.$2,
                clientPrice: p.$3,
              ),
            )
            .toList(),
      );
    }
  }
}

class _DemoRepair {
  const _DemoRepair({
    required this.date,
    required this.mileage,
    required this.works,
    required this.parts,
  });

  final String date;
  final int mileage;
  final List<(String, double)> works;
  final List<(String, double, double)> parts;
}
