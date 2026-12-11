import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data' show Endian;

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:pub_semver/pub_semver.dart';

const garageVersion = String.fromEnvironment(
  'GARAGE_VERSION',
  defaultValue: '1.4.16',
);
const _repo = String.fromEnvironment(
  'GARAGE_RELEASE_REPO',
  defaultValue: 'qeereell/garage-crm',
);
const _bundleLimit = 200 * 1024 * 1024;
const _manifestLimit = 1024 * 1024;

class UpdateAsset {
  const UpdateAsset(
    this.version,
    this.url,
    this.size,
    this.sha256, [
    this.notes = '',
  ]);
  final Version version;
  final Uri url;
  final int size;
  final String sha256;
  final String notes;
}

class DownloadCancellation {
  bool _cancelled = false;
  void Function()? _abort;
  bool get cancelled => _cancelled;
  void cancel() {
    _cancelled = true;
    _abort?.call();
  }
}

class WindowsUpdate {
  static const files = <String>{
    'garage_crm.exe',
    'flutter_windows.dll',
    'sqlite3.dll',
    'file_selector_windows_plugin.dll',
    'url_launcher_windows_plugin.dll',
    'msvcp140.dll',
    'vcruntime140.dll',
    'vcruntime140_1.dll',
  };

  Future<UpdateAsset?> check() async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12);
    try {
      final request = await client.getUrl(
        Uri.https('api.github.com', '/repos/$_repo/releases/latest'),
      );
      request.headers.set('User-Agent', 'GarageCRM/$garageVersion');
      request.headers.set('Accept', 'application/vnd.github+json');
      request.followRedirects = false;
      final response = await request.close().timeout(
        const Duration(seconds: 15),
      );
      if (response.statusCode == HttpStatus.notFound) {
        throw StateError(
          'Канал обновлений недоступен или первый выпуск ещё не опубликован.',
        );
      }
      if (response.statusCode != HttpStatus.ok) {
        throw StateError('Сервис обновлений ответил кодом ${response.statusCode}');
      }
      final bytes = <int>[];
      await for (final chunk in response.timeout(const Duration(seconds: 15))) {
        bytes.addAll(chunk);
        if (bytes.length > _manifestLimit) {
          throw const FormatException('Описание обновления слишком большое');
        }
      }
      return parseRelease(
        jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>,
        Version.parse(garageVersion),
      );
    } finally {
      client.close(force: true);
    }
  }

  static UpdateAsset? parseRelease(
    Map<String, dynamic> release,
    Version current,
  ) {
    if (release['draft'] == true || release['prerelease'] == true) return null;
    final tag = release['tag_name'] as String;
    final version = Version.parse(tag.replaceFirst(RegExp(r'^v'), ''));
    if (version <= current || version.isPreRelease) return null;
    final name = 'GarageCRM-Windows-x64-$version.zip';
    final assets = (release['assets'] as List<dynamic>)
        .whereType<Map<String, dynamic>>();
    final asset = assets
        .where((item) => item['name'] == name && item['state'] == 'uploaded')
        .singleOrNull;
    if (asset == null) throw StateError('Релиз не содержит пакет Windows x64');
    final digest = asset['digest'];
    final size = asset['size'];
    final url = Uri.parse(asset['browser_download_url'] as String);
    if (size is! int ||
        size <= 0 ||
        size > _bundleLimit ||
        digest is! String ||
        !RegExp(r'^sha256:[a-f0-9]{64}$').hasMatch(digest) ||
        url !=
            Uri.https('github.com', '/$_repo/releases/download/$tag/$name')) {
      throw const FormatException('Неполные данные проверки пакета');
    }
    final body = release['body'];
    return UpdateAsset(
      version,
      url,
      size,
      digest.substring(7),
      body is String ? body.trim() : '',
    );
  }

  Future<Directory> download(
    UpdateAsset update,
    DownloadCancellation cancel,
    void Function(double) onProgress, {
    Directory? workspace,
  }) async {
    final stage = await (workspace ?? Directory.systemTemp).createTemp(
      'garage-update-',
    );
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12);
    cancel._abort = () => client.close(force: true);
    try {
      _requireActive(cancel);
      final package = File(p.join(stage.path, 'package.zip'));
      final response = await _request(client, update.url);
      if (response.statusCode != HttpStatus.ok ||
          (response.contentLength >= 0 &&
              response.contentLength != update.size)) {
        throw StateError('Сервер вернул неполный пакет');
      }
      var received = 0;
      final output = await package.open(mode: FileMode.writeOnly);
      try {
        await for (final chunk in response.timeout(
          const Duration(seconds: 25),
        )) {
          _requireActive(cancel);
          received += chunk.length;
          if (received > update.size) {
            throw StateError('Размер пакета превышает ожидаемый');
          }
          await output.writeFrom(chunk);
          onProgress(received / update.size);
        }
      } finally {
        await output.close();
      }
      _requireActive(cancel);
      final digest = await sha256.bind(package.openRead()).first;
      if (received != update.size || digest.toString() != update.sha256) {
        throw StateError(
          'Проверка целостности не пройдена. Загрузите обновление ещё раз.',
        );
      }
      final packagePath = package.path;
      final extracted = p.join(stage.path, 'bundle');
      await _unpackInBackground(packagePath, extracted);
      _requireActive(cancel);
      await package.delete();
      return stage;
    } catch (_) {
      await stage.delete(recursive: true);
      rethrow;
    } finally {
      cancel._abort = null;
      client.close(force: true);
    }
  }

  Future<HttpClientResponse> _request(HttpClient client, Uri url) async {
    var target = url;
    for (var hop = 0; hop < 4; hop++) {
      final request = await client.getUrl(target);
      request.followRedirects = false;
      final response = await request.close().timeout(
        const Duration(seconds: 20),
      );
      if (!response.isRedirect) return response;
      final location = response.headers.value(HttpHeaders.locationHeader);
      if (location == null) break;
      final next = target.resolve(location);
      if (next.scheme != 'https' ||
          next.userInfo.isNotEmpty ||
          !const {
            'github.com',
            'release-assets.githubusercontent.com',
            'objects.githubusercontent.com',
          }.contains(next.host)) {
        throw StateError('Не удалось проверить источник загрузки.');
      }
      await response.drain<void>().timeout(const Duration(seconds: 10));
      target = next;
    }
    throw StateError('Слишком много перенаправлений при загрузке');
  }

  void _requireActive(DownloadCancellation cancel) {
    if (cancel.cancelled) throw StateError('Загрузка отменена');
  }

  static Future<void> _unpackInBackground(String path, String into) =>
      Isolate.run(() => _unpack(path, into));

  static void _unpack(String path, String into) {
    final input = InputFileStream(path);
    try {
      final archive = ZipDecoder().decodeStream(input);
      final binary = archive
          .where(
            (entry) =>
                entry.isFile &&
                entry.name.replaceAll(r'\', '/').split('/').last ==
                    'garage_crm.exe',
          )
          .single;
      final prefix = binary.name.replaceAll(r'\', '/').split('/')..removeLast();
      if (prefix.length > 1) {
        throw const FormatException('Неизвестная структура пакета');
      }

      final seen = <String>{};
      var expanded = 0;
      for (final entry in archive) {
        final parts = entry.name.replaceAll(r'\', '/').split('/');
        if (parts.last.isEmpty) parts.removeLast();
        if (entry.isSymbolicLink ||
            parts.any(
              (part) =>
                  !RegExp(r'^[a-zA-Z0-9_.-]+$').hasMatch(part) ||
                  part == '.' ||
                  part.endsWith('.') ||
                  RegExp(
                    r'^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(?:\.|$)',
                    caseSensitive: false,
                  ).hasMatch(part),
            )) {
          throw const FormatException('В пакете найден недопустимый путь');
        }
        if (prefix.isNotEmpty &&
            (parts.isEmpty || parts.removeAt(0) != prefix.single)) {
          throw const FormatException('Файл за пределами папки пакета');
        }
        if (!entry.isFile) continue;
        final name = parts.join('/');
        if (parts.isEmpty ||
            !seen.add(name.toLowerCase()) ||
            (parts.length == 1 && !files.contains(name)) ||
            (parts.length > 1 && parts.first != 'data')) {
          throw const FormatException('Неожиданный файл в пакете');
        }
        expanded += entry.size;
        if (expanded > _bundleLimit * 2) {
          throw const FormatException('Пакет слишком большой');
        }
        final file = File(p.joinAll([into, ...parts]));
        file.parent.createSync(recursive: true);
        final output = OutputFileStream(file.path);
        try {
          entry.writeContent(output);
        } finally {
          output.closeSync();
        }
        if (file.lengthSync() != entry.size) {
          throw const FormatException('Файл в пакете повреждён');
        }
      }
      if (!seen.containsAll({
        ...files,
        'data/app.so',
        'data/icudtl.dat',
        'data/flutter_assets/assets/car_database.json',
      })) {
        throw const FormatException('В пакете отсутствуют файлы приложения');
      }
      final exe = File(p.join(into, 'garage_crm.exe')).openSync();
      try {
        final header = ByteData.sublistView(exe.readSync(64));
        if (header.getUint16(0, Endian.little) != 0x5a4d) {
          throw const FormatException('EXE повреждён');
        }
        exe.setPositionSync(header.getUint32(60, Endian.little));
        final pe = ByteData.sublistView(exe.readSync(6));
        if (pe.getUint32(0, Endian.little) != 0x4550 ||
            pe.getUint16(4, Endian.little) != 0x8664) {
          throw const FormatException(
            'Пакет предназначен для другой платформы',
          );
        }
      } finally {
        exe.closeSync();
      }
    } finally {
      input.closeSync();
    }
  }

  Future<void> startInstaller(Directory stage, Version version) async {
    final installed = File(Platform.resolvedExecutable).parent;
    final source = Directory(p.join(stage.path, 'bundle'));
    final attemptDir = await stage.createTemp('installer-');
    final script = File(p.join(attemptDir.path, 'install.ps1'));
    final plan = File(p.join(attemptDir.path, 'install.json'));
    final ready = File(p.join(attemptDir.path, 'installer.ready'));

    await script.writeAsString(
      await rootBundle.loadString('assets/install_update.ps1'),
    );
    await plan.writeAsString(
      jsonEncode({
        'currentProcess': pid,
        'version': version.toString(),
        'installed': installed.path,
        'source': source.path,
        'ready': ready.path,
        'entries': [...files, 'data'],
      }),
    );
    final system = Platform.environment['SystemRoot'];
    if (system == null) throw StateError('Не найден системный каталог Windows');
    final worker = await Process.start(
      p.join(system, 'System32', 'WindowsPowerShell', 'v1.0', 'powershell.exe'),
      [
        '-NoProfile',
        '-NonInteractive',
        '-WindowStyle',
        'Hidden',
        '-ExecutionPolicy',
        'RemoteSigned',
        '-File',
        script.path,
        '-PlanPath',
        plan.path,
      ],

      workingDirectory: stage.path,
    );
    unawaited(worker.stdout.drain<void>());
    final errors = worker.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .join();
    int? exitCode;
    unawaited(
      worker.exitCode.then((code) {
        exitCode = code;
      }),
    );
    final timer = Stopwatch()..start();
    while (timer.elapsed < const Duration(minutes: 2)) {
      if (await ready.exists()) return;
      if (exitCode != null) {
        final reason = (await errors).trim();
        if (reason.contains('GARAGE_DISK_FULL')) {
          throw StateError(
            'Недостаточно места на диске с программой. Освободите место и повторите установку.',
          );
        }
        throw StateError('Установщик завершился с кодом $exitCode. $reason');
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    worker.kill();
    await worker.exitCode;
    throw StateError(
      'Подготовка файлов заняла больше двух минут. Повторите установку.',
    );
  }
}
