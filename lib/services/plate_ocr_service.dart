import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import '../utils/plate_number_parser.dart';

/// Результат OCR-сканирования госномера.
class PlateOcrResult {
  const PlateOcrResult({
    required this.rawText,
    required this.plates,
    this.errorMessage,
  });

  final String rawText;
  final List<String> plates;
  final String? errorMessage;

  bool get hasPlates => plates.isNotEmpty;
  bool get hasText => rawText.trim().isNotEmpty;
}

/// Офлайн-распознавание текста через Google ML Kit.
///
/// На Windows/Linux/macOS ML Kit недоступен — возвращается понятная ошибка.
class PlateOcrService {
  PlateOcrService({TextRecognizer? recognizer})
      : _recognizer = recognizer ?? TextRecognizer(script: TextRecognitionScript.latin);

  final TextRecognizer _recognizer;
  bool _disposed = false;

  static bool get isSupported {
    if (kIsWeb) return false;
    return Platform.isAndroid || Platform.isIOS;
  }

  Future<PlateOcrResult> recognizeFromFile(String imagePath) async {
    if (!isSupported) {
      return const PlateOcrResult(
        rawText: '',
        plates: [],
        errorMessage:
            'Распознавание номера работает на Android и iOS. '
            'На этом устройстве введите госномер вручную.',
      );
    }

    try {
      final input = InputImage.fromFilePath(imagePath);
      final recognized = await _recognizer.processImage(input);
      final raw = recognized.text;
      final plates = PlateNumberParser.extractPlates(raw);

      if (raw.trim().isEmpty) {
        return const PlateOcrResult(
          rawText: '',
          plates: [],
          errorMessage: 'Не удалось распознать номер. Введите вручную.',
        );
      }

      if (plates.isEmpty) {
        return PlateOcrResult(
          rawText: raw,
          plates: const [],
          errorMessage:
              'Текст распознан, но госномер не найден. Проверьте фото или введите вручную.',
        );
      }

      return PlateOcrResult(rawText: raw, plates: plates);
    } catch (e) {
      return PlateOcrResult(
        rawText: '',
        plates: const [],
        errorMessage: 'Ошибка распознавания: $e',
      );
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _recognizer.close();
  }
}
