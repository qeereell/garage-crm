import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Сохранение фотографий автомобилей в папку приложения.
class CarPhotoStorage {
  CarPhotoStorage._();

  static const _subdir = 'car_photos';

  static Future<Directory> _photosDir() async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(base.path, _subdir));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Копирует выбранный файл в хранилище и возвращает путь.
  static Future<String> saveForCar(int carId, String sourcePath) async {
    final source = File(sourcePath);
    if (!await source.exists()) {
      throw StateError('Файл фото не найден');
    }

    final ext = p.extension(sourcePath);
    final safeExt = ext.isEmpty ? '.jpg' : ext.toLowerCase();
    final dest = File(p.join((await _photosDir()).path, '$carId$safeExt'));

    if (await dest.exists()) {
      await dest.delete();
    }
    await source.copy(dest.path);
    return dest.path;
  }

  static Future<void> deleteIfExists(String? imagePath) async {
    if (imagePath == null || imagePath.isEmpty) return;
    final file = File(imagePath);
    if (await file.exists()) {
      await file.delete();
    }
  }
}
