import 'dart:async';
import 'dart:io';

import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../database/database_helper.dart';
import '../services/windows_update.dart';
import 'desktop_app.dart';
import 'desktop_training.dart';
import 'desktop_appearance.dart';

class DesktopSettings extends StatefulWidget {
  const DesktopSettings({
    super.key,
    required this.database,
    required this.mode,
    required this.palette,
    required this.appearanceBusy,
    required this.appearanceError,
    required this.onAppearanceChanged,
  });

  final DatabaseHelper database;
  final ThemeMode mode;
  final DesktopPalette palette;
  final bool appearanceBusy;
  final String? appearanceError;
  final void Function(ThemeMode, DesktopPalette) onAppearanceChanged;

  @override
  State<DesktopSettings> createState() => _DesktopSettingsState();
}

class _DesktopSettingsState extends State<DesktopSettings> {
  static const _dbType = [
    XTypeGroup(label: 'SQLite', extensions: ['db', 'sqlite', 'sqlite3']),
  ];
  final _update = WindowsUpdate();
  final _files = FileSelectorPlatform.instance;
  bool _backupBusy = false;
  bool _updateBusy = false;
  bool _installing = false;
  DownloadCancellation? _cancel;
  Directory? _ready;
  double? _progress;
  String? _updateMessage;
  UpdateAsset? _offered;
  String? _backupMessage;

  @override
  void dispose() {
    _cancel?.cancel();
    final stage = _ready;
    if (stage != null && !_installing) {
      unawaited(
        stage
            .delete(recursive: true)
            .then<void>((_) {}, onError: (Object _) {}),
      );
    }
    super.dispose();
  }

  String _stamp() => DateTime.now()
      .toIso8601String()
      .replaceAll(RegExp(r'[^0-9T]'), '')
      .substring(0, 15);

  Future<void> _backup() async {
    await _backupAction(() async {
      final target = await _files.getSaveLocation(
        acceptedTypeGroups: _dbType,
        options: SaveDialogOptions(suggestedName: 'GarageCRM-${_stamp()}.db'),
      );
      if (target == null) return null;
      await widget.database.createBackup(target.path);
      return 'Копия сохранена · ${target.path}';
    });
  }

  Future<void> _restore() async {
    await _backupAction(() async {
      final file = await _files.openFile(acceptedTypeGroups: _dbType);
      if (file == null || !mounted) return null;
      final approved = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Восстановить базу из копии?'),
          content: const Text(
            'Данные в программе будут заменены. Перед восстановлением текущая база будет сохранена отдельно.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Восстановить'),
            ),
          ],
        ),
      );
      if (approved != true) return null;
      final db = await widget.database.database;
      await widget.database.createBackup(
        '${db.path}.before-restore-${DateTime.now().microsecondsSinceEpoch}.db',
      );
      await widget.database.restoreBackup(file.path);
      return 'База восстановлена';
    });
  }

  Future<void> _backupAction(Future<String?> Function() action) async {
    if (_backupBusy || _updateBusy) return;
    setState(() {
      _backupBusy = true;
      _backupMessage = null;
    });
    try {
      final message = await action();
      if (mounted) setState(() => _backupMessage = message);
    } catch (error) {
      if (mounted) {
        setState(
          () => _backupMessage = error is StateError
              ? error.message.toString()
              : 'Операция с копией не выполнена. Проверьте файл и доступ к папке.',
        );
      }
    } finally {
      if (mounted) setState(() => _backupBusy = false);
    }
  }

  Future<void> _checkForUpdate() async {
    if (_updateBusy || _backupBusy) return;
    setState(() {
      _updateBusy = true;
      _offered = null;
      _updateMessage = 'Проверяем обновления…';
    });
    try {
      final asset = await _update.check();
      if (!mounted) return;
      if (asset == null) {
        setState(() => _updateMessage = 'Обновлений нет');
        return;
      }
      final proceed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Доступно обновление ${asset.version}'),
          scrollable: true,
          content: SizedBox(
            width: 440,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Что нового',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                SelectableText(
                  asset.notes.isEmpty
                      ? 'Описание выпуска отсутствует.'
                      : asset.notes,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Загрузить'),
            ),
          ],
        ),
      );
      if (!mounted) return;
      if (proceed != true) {
        setState(() => _updateMessage = 'Доступна версия ${asset.version}');
        return;
      }
      final cancel = DownloadCancellation();
      setState(() {
        _offered = asset;
        _cancel = cancel;
        _progress = 0;
        _updateMessage = 'Загрузка версии ${asset.version}';
      });
      final staged = await _update.download(asset, cancel, (progress) {
        if (mounted &&
            (_progress == null ||
                progress - _progress! >= 0.01 ||
                progress == 1)) {
          setState(() => _progress = progress);
        }
      });
      if (!mounted) {
        await staged.delete(recursive: true);
        return;
      }
      setState(() {
        _ready = staged;
        _updateMessage = 'Версия ${asset.version} загружена и проверена';
      });
    } catch (error) {
      if (mounted) {
        setState(
          () => _updateMessage = _cancel?.cancelled == true
              ? 'Загрузка отменена'
              : error is StateError
              ? error.message.toString()
              : 'Обновление не загружено. Проверьте интернет и повторите.',
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _progress = null;
          _cancel = null;
          _updateBusy = false;
        });
      }
    }
  }

  Future<void> _apply() async {
    final stage = _ready;
    if (stage == null || _updateBusy || _backupBusy) return;
    setState(() {
      _updateBusy = true;
      _installing = true;
      _updateMessage = 'Сохраняем базу перед обновлением…';
    });
    try {
      final db = await widget.database.database;
      final backup = p.join(
        p.dirname(db.path),
        'GarageCRM-before-update-${DateTime.now().microsecondsSinceEpoch}.db',
      );
      await widget.database.createBackup(backup);
      await _update.startInstaller(stage, _offered!.version);
      await widget.database.close();
      exit(0);
    } catch (error) {
      if (mounted) {
        setState(() {
          _updateBusy = false;
          _installing = false;
          _updateMessage = error is StateError
              ? error.message.toString()
              : 'Не удалось подготовить установку. Повторите попытку.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            icon: const Icon(Icons.school_outlined),
            label: const Text('Пройти обучение'),
            onPressed: _updateBusy || _backupBusy
                ? null
                : () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (context) =>
                          DesktopTraining(onExit: () => Navigator.pop(context)),
                    ),
                  ),
          ),
        ),
        const SizedBox(height: 16),
        _appearancePanel(),
        const SizedBox(height: 16),
        DesktopPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Обновление приложения',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              const Text('Установлена версия $garageVersion'),
              if (_offered case final asset?) ...[
                const SizedBox(height: 12),
                Text(
                  'Что нового в версии ${asset.version}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                SelectableText(
                  asset.notes.isEmpty
                      ? 'Автор выпуска не добавил описание изменений.'
                      : asset.notes,
                ),
              ],
              if (_progress != null) ...[
                const SizedBox(height: 12),
                LinearProgressIndicator(value: _progress),
                Text('${(_progress! * 100).round()} %'),
              ],
              if (_updateMessage != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(_updateMessage!),
                ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (_ready == null)
                    FilledButton(
                      onPressed: _updateBusy || _backupBusy
                          ? null
                          : _checkForUpdate,
                      child: const Text('Проверить обновления'),
                    )
                  else
                    FilledButton(
                      onPressed: _updateBusy || _backupBusy ? null : _apply,
                      child: const Text('Установить'),
                    ),
                  if (_cancel != null)
                    TextButton(
                      onPressed: _cancel!.cancel,
                      child: const Text('Отменить загрузку'),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        DesktopPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Резервная копия базы',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              const Text(
                'Создайте копию заказов, машин и клиентов для восстановления или переноса.',
              ),
              if (_backupBusy) const LinearProgressIndicator(),
              if (_backupMessage != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(_backupMessage!),
                ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.tonal(
                    onPressed: _updateBusy || _backupBusy ? null : _backup,
                    child: const Text('Создать копию'),
                  ),
                  OutlinedButton(
                    onPressed: _updateBusy || _backupBusy ? null : _restore,
                    child: const Text('Восстановить из копии'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _appearancePanel() {
    final theme = Theme.of(context);
    final error = widget.appearanceError;
    return DesktopPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Оформление', style: theme.textTheme.titleLarge),
          const SizedBox(height: 12),
          Text('Тема', style: theme.textTheme.titleSmall),
          const SizedBox(height: 6),
          SegmentedButton<ThemeMode>(
            segments: const [
              ButtonSegment(
                value: ThemeMode.light,
                label: Text('Светлая'),
                icon: Icon(Icons.light_mode_outlined),
              ),
              ButtonSegment(
                value: ThemeMode.dark,
                label: Text('Тёмная'),
                icon: Icon(Icons.dark_mode_outlined),
              ),
            ],
            selected: {widget.mode},
            showSelectedIcon: false,
            onSelectionChanged: widget.appearanceBusy
                ? null
                : (value) =>
                      widget.onAppearanceChanged(value.single, widget.palette),
          ),
          const SizedBox(height: 16),
          Text('Цветовая схема', style: theme.textTheme.titleSmall),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final palette in DesktopPalette.values)
                ChoiceChip(
                  label: Text(palette.label),
                  avatar: DecoratedBox(
                    decoration: BoxDecoration(
                      color: palette.seed,
                      shape: BoxShape.circle,
                      border: Border.all(color: theme.colorScheme.outline),
                    ),
                    child: const SizedBox.square(dimension: 14),
                  ),
                  selected: palette == widget.palette,
                  onSelected: widget.appearanceBusy
                      ? null
                      : (selected) {
                          if (selected) {
                            widget.onAppearanceChanged(widget.mode, palette);
                          }
                        },
                ),
            ],
          ),
          if (error != null) ...[
            const SizedBox(height: 8),
            Text(error, style: TextStyle(color: theme.colorScheme.error)),
          ],
        ],
      ),
    );
  }
}
