import 'package:flutter_test/flutter_test.dart';
import 'package:garage_crm/services/car_database_service.dart';
import 'package:garage_crm/utils/fuzzy_search.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await CarDatabaseService.instance.load();
  });

  test('база содержит >= 30 марок', () {
    expect(CarDatabaseService.instance.brands.length, greaterThanOrEqualTo(30));
  });

  test('той → Toyota', () {
    final results = CarDatabaseService.instance.searchBrands('той');
    expect(results.first.name, 'Toyota');
  });

  test('лада → Lada', () {
    final results = CarDatabaseService.instance.searchBrands('лада');
    expect(results.first.name, 'Lada');
  });

  test('бмв → BMW', () {
    final results = CarDatabaseService.instance.searchBrands('бмв');
    expect(results.first.name, 'BMW');
  });

  test('ха → Haval среди результатов', () {
    final results = CarDatabaseService.instance.searchBrands('ха');
    expect(results.any((b) => b.name == 'Haval'), isTrue);
  });

  test('модели Toyota после выбора марки', () {
    final models = CarDatabaseService.instance.getModelsForBrand('Toyota');
    expect(models.any((m) => m.name == 'Camry'), isTrue);
    expect(models.length, greaterThanOrEqualTo(5));
  });

  test('русские алиасы справочника находятся в своих марках', () {
    final service = CarDatabaseService.instance;
    for (final brand in service.brands) {
      expect(brand.aliases, isNotEmpty, reason: brand.name);
      for (final alias in brand.aliases) {
        expect(service.searchBrands(alias, prefixOnly: true), contains(brand));
      }
      for (final model in brand.models) {
        for (final alias in model.aliases) {
          expect(
            service.searchModels(brand.name, alias),
            contains(model),
            reason: '${brand.name} · ${model.name} · $alias',
          );
        }
      }
    }
    expect(service.searchModelPairs('КАМРИ').first, (
      brand: 'Toyota',
      model: 'Camry',
    ));
    expect(service.searchModelPairs('Фольксваген  Туарег').first, (
      brand: 'Volkswagen',
      model: 'Touareg',
    ));
    expect(service.searchModelPairs('Монджаро').first, (
      brand: 'Geely',
      model: 'Monjaro',
    ));
  });

  test('поиск модели Camry у Toyota', () {
    final models = CarDatabaseService.instance.searchModels('Toyota', 'cam');
    expect(models.first.name, 'Camry');
  });

  test('годы Camry содержат диапазон', () {
    final camry = CarDatabaseService.instance
        .getModelsForBrand('Toyota')
        .firstWhere((m) => m.name == 'Camry');
    final years = camry.suggestedYears;
    expect(years, isNotEmpty);
    expect(years.first, DateTime.now().year);
    expect(years.contains(2015), isTrue);
  });

  test('неизвестная модель добавляется в каталог при ensure', () async {
    final brand = await CarDatabaseService.instance.ensureBrandAndModel(
      brandName: 'Toyota',
      modelName: 'TestCustomModelXYZ',
    );
    expect(brand.name, 'Toyota');
    expect(brand.models.any((m) => m.name == 'TestCustomModelXYZ'), isTrue);
    expect(
      CarDatabaseService.instance
          .searchModels('Toyota', 'TestCustom')
          .any((m) => m.name == 'TestCustomModelXYZ'),
      isTrue,
    );
  });

  test('неизвестная марка добавляется в каталог', () async {
    final brand = await CarDatabaseService.instance.ensureBrandAndModel(
      brandName: 'MyGarageBrand',
      modelName: 'Special',
    );
    expect(brand.id.startsWith('custom_'), isTrue);
    expect(
      CarDatabaseService.instance.searchBrands('MyGarage').first.name,
      'MyGarageBrand',
    );
  });

  test('FuzzySearch приоритет точных совпадений', () {
    final ranked = FuzzySearch.rank(
      query: 'ki',
      items: ['Kia', 'Skoda', 'Nikita'],
      fields: (s) => [s],
    );
    expect(ranked.first, 'Kia');
  });

  test(
    'расширенный каталог ищет русские названия и сохраняет свои модели после перезагрузки',
    () async {
      final service = CarDatabaseService.instance;
      await service.reloadCustom();
      expect(service.searchModels('ваз', 'искра').first.name, 'Iskra');
      expect(service.searchModels('тенет', 'т7').first.name, 'T7');
      expect(service.searchModels('белджи', 'икс 70').first.name, 'X70');
      expect(service.searchModels('лада', 'семёрка').first.name, '2107');
      expect(
        service.searchModels('Toyota', 'TestCustom').single.name,
        'TestCustomModelXYZ',
      );
      expect(
        service.searchBrands('MyGarage').single.models.single.name,
        'Special',
      );
    },
  );
}
