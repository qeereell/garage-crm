import 'package:flutter_test/flutter_test.dart';
import 'package:garage_crm/utils/plate_number_parser.dart';

void main() {
  group('PlateNumberParser.extractPlates', () {
    test('А777АА', () {
      expect(PlateNumberParser.extractPlates('А777АА'), ['А777АА']);
    });

    test('пробелы: В 222 ВВ', () {
      expect(PlateNumberParser.extractPlates('В 222 ВВ'), ['В222ВВ']);
    });

    test('с регионом: С333СС 197 → без региона', () {
      expect(PlateNumberParser.extractPlates('С333СС 197'), ['С333СС']);
    });

    test('латиница OCR → кириллица', () {
      expect(PlateNumberParser.extractPlates('A111AA'), ['А111АА']);
      expect(PlateNumberParser.extractPlates('B222BB'), ['В222ВВ']);
    });

    test('дефисы и мусор вокруг', () {
      expect(
        PlateNumberParser.extractPlates('госномер: А-123-ВС регион'),
        ['А123ВС'],
      );
    });

    test('формат XX999XX', () {
      expect(PlateNumberParser.extractPlates('АВ123СХ77'), ['АВ123СХ']);
    });

    test('несколько номеров', () {
      final plates = PlateNumberParser.extractPlates('А111АА и В222ВВ');
      expect(plates, containsAll(['А111АА', 'В222ВВ']));
    });

    test('пустой / без номера', () {
      expect(PlateNumberParser.extractPlates(''), isEmpty);
      expect(PlateNumberParser.extractPlates('просто текст'), isEmpty);
    });
  });
}
