import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:garage_crm/services/windows_update.dart';
import 'package:path/path.dart' as p;
import 'package:pub_semver/pub_semver.dart';

List<int> bundle({bool badPath = false}) {
  final archive = Archive();
  final exe = ByteData(70)
    ..setUint16(0, 0x5a4d, Endian.little)
    ..setUint32(60, 64, Endian.little)
    ..setUint32(64, 0x4550, Endian.little)
    ..setUint16(68, 0x8664, Endian.little);
  for (final name in {
    ...WindowsUpdate.files,
    'data/app.so',
    'data/icudtl.dat',
    'data/flutter_assets/assets/car_database.json',
    if (badPath) 'data/../../outside.dll',
  }) {
    final bytes = name == 'garage_crm.exe' ? exe.buffer.asUint8List() : [0x42];
    archive.addFile(
      ArchiveFile('GarageCRM-Windows-x64-9.0.0/$name', bytes.length, bytes),
    );
  }
  return ZipEncoder().encode(archive);
}

void main() {
  final packedRelease = Platform.environment['GARAGE_TEST_PACKAGE'];
  if (packedRelease != null) {
    test('готовый Windows ZIP распаковывается штатным загрузчиком', () async {
      final package = File(packedRelease);
      final size = await package.length();
      final digest = await sha256.bind(package.openRead()).first;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        request.response.contentLength = size;
        await request.response.addStream(package.openRead());
        await request.response.close();
      });
      Directory? stage;
      try {
        stage = await WindowsUpdate().download(
          UpdateAsset(
            Version(9, 0, 0),
            Uri.parse('http://127.0.0.1:${server.port}/'),
            size,
            digest.toString(),
          ),
          DownloadCancellation(),
          (_) {},
        );
        expect(
          await File(p.join(stage.path, 'bundle', 'garage_crm.exe')).exists(),
          isTrue,
        );
      } finally {
        await server.close(force: true);
        await stage?.delete(recursive: true);
      }
    });
  }
  test(
    'принят только опубликованный x64-пакет фиксированного репозитория с SHA-256',
    () {
      final digest = List.filled(64, '0').join();
      final asset = <String, Object>{
        'name': 'GarageCRM-Windows-x64-9.0.0.zip',
        'state': 'uploaded',
        'size': 100,
        'digest': 'sha256:$digest',
        'browser_download_url':
            'https://github.com/qeereell/garage-crm/releases/download/v9.0.0/GarageCRM-Windows-x64-9.0.0.zip',
      };
      final release = {
        'tag_name': 'v9.0.0',
        'body': '  Добавлена история заказов  ',
        'assets': [asset],
      };
      expect(
        WindowsUpdate.parseRelease(release, Version(8, 0, 0))?.sha256,
        digest,
      );
      expect(WindowsUpdate.parseRelease(release, Version(9, 0, 0)), isNull);
      expect(
        WindowsUpdate.parseRelease(release, Version(8, 0, 0))?.notes,
        'Добавлена история заказов',
      );
      asset['browser_download_url'] = 'https://example.com/same.zip';
      expect(
        () => WindowsUpdate.parseRelease(release, Version(8, 0, 0)),
        throwsFormatException,
      );
    },
  );

  test(
    'загрузка пакета проверяет размер и хеш, прерывание убирает неполные файлы',
    () async {
      final fixture = await Directory.systemTemp.createTemp(
        'garage-update-test-',
      );
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final valid = bundle();
      final unsafe = bundle(badPath: true);
      server.listen((request) async {
        final response = request.response;
        final data = request.uri.path == '/unsafe' ? unsafe : valid;
        if (request.uri.path == '/partial') {
          response.add(data.take(20).toList());
        } else {
          response.contentLength = data.length;
          response.add(data);
        }
        await response.close();
      });
      final url = Uri.parse('http://127.0.0.1:${server.port}');
      final service = WindowsUpdate();
      Future<Directory> get(
        String route,
        List<int> data, {
        String? digest,
        bool cancel = false,
      }) {
        final token = DownloadCancellation();
        return service.download(
          UpdateAsset(
            Version(9, 0, 0),
            url.resolve(route),
            data.length,
            digest ?? sha256.convert(data).toString(),
          ),
          token,
          (_) {
            if (cancel) token.cancel();
          },
          workspace: fixture,
        );
      }

      try {
        final db = await File(
          p.join(fixture.path, 'untouched.db'),
        ).writeAsString('sentinel');
        final ready = await get('/valid', valid);
        expect(
          await File(p.join(ready.path, 'bundle', 'garage_crm.exe')).exists(),
          isTrue,
        );
        await ready.delete(recursive: true);
        await expectLater(get('/partial', valid), throwsStateError);
        await expectLater(
          get('/valid', valid, digest: List.filled(64, '0').join()),
          throwsStateError,
        );
        await expectLater(
          get('/valid', valid, cancel: true),
          throwsA(anything),
        );
        await expectLater(get('/unsafe', unsafe), throwsA(anything));
        expect(
          await fixture.list().map((entry) => p.basename(entry.path)).toList(),
          ['untouched.db'],
        );
        expect(await db.readAsString(), 'sentinel');
      } finally {
        await server.close(force: true);
        await fixture.delete(recursive: true);
      }
    },
  );
}
