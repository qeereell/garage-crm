import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../database/database_helper.dart';
import '../models/car.dart';
import '../models/client.dart';
import '../widgets/garage_logo.dart';
import 'desktop_appearance.dart';
import 'desktop_calendar.dart';
import 'desktop_directory.dart';
import 'desktop_history.dart';
import 'desktop_order.dart';
import 'desktop_settings.dart';
import 'desktop_training.dart';

class DesktopApp extends StatefulWidget {
  const DesktopApp({
    super.key,
    this.database,
    this.preferences,
    this.offerTraining = false,
  });

  final bool offerTraining;
  final DatabaseHelper? database;
  final SharedPreferences? preferences;

  @override
  State<DesktopApp> createState() => _DesktopAppState();
}

class _DesktopAppState extends State<DesktopApp> {
  static const _appearanceKey = 'desktop_appearance';
  late ThemeMode _mode;
  late DesktopPalette _palette;
  late bool _training =
      widget.offerTraining &&
      widget.preferences?.getBool('desktop_training_seen') != true;
  bool _saving = false;
  String? _saveError;

  @override
  void initState() {
    super.initState();
    final stored = widget.preferences?.get(_appearanceKey);
    final parts = stored is String ? stored.split('/') : const <String>[];
    _mode = parts.firstOrNull == 'dark' ? ThemeMode.dark : ThemeMode.light;
    _palette =
        DesktopPalette.values
            .where((palette) => palette.name == parts.lastOrNull)
            .firstOrNull ??
        DesktopPalette.green;
  }

  Future<void> _changeAppearance(ThemeMode mode, DesktopPalette palette) async {
    if (_saving) return;
    final previousMode = _mode;
    final previousPalette = _palette;
    setState(() {
      _mode = mode;
      _palette = palette;
      _saving = true;
      _saveError = null;
    });
    try {
      final prefs = widget.preferences ?? await SharedPreferences.getInstance();
      if (!await prefs.setString(
        _appearanceKey,
        '${mode.name}/${palette.name}',
      )) {
        throw StateError('Appearance preferences were not saved');
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _mode = previousMode;
        _palette = previousPalette;
        _saveError = 'Не удалось сохранить оформление. Попробуйте ещё раз.';
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Гараж CRM',
      debugShowCheckedModeBanner: false,
      locale: const Locale('ru'),
      supportedLocales: const [Locale('ru')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: _palette.theme(Brightness.light),
      darkTheme: _palette.theme(Brightness.dark),
      themeMode: _mode,
      themeAnimationDuration: Duration.zero,
      home: _training
          ? DesktopTraining(
              onExit: () async {
                setState(() => _training = false);
                try {
                  await widget.preferences?.setBool(
                    'desktop_training_seen',
                    true,
                  );
                } catch (_) {
                  // A read-only profile may see the introduction again.
                }
              },
            )
          : DesktopShell(
              database: widget.database ?? DatabaseHelper.instance,
              mode: _mode,
              palette: _palette,
              appearanceBusy: _saving,
              appearanceError: _saveError,
              onAppearanceChanged: _changeAppearance,
            ),
    );
  }
}

class DesktopShell extends StatefulWidget {
  const DesktopShell({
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
  State<DesktopShell> createState() => _DesktopShellState();
}

class _DesktopShellState extends State<DesktopShell> {
  int _section = 0;
  int _draft = 0;
  int? _savedRepair;
  Car? _car;
  Client? _client;

  void _newOrder({Car? car, Client? client}) {
    setState(() {
      _car = car;
      _client = client;
      _section = 0;
      _draft++;
    });
  }

  void _showSavedOrder(int id) {
    setState(() {
      _savedRepair = id;
      _section = 1;
    });
  }

  @override
  Widget build(BuildContext context) {
    final db = widget.database;
    final body = switch (_section) {
      0 => DesktopOrder(
        key: ValueKey(_draft),
        database: db,
        initialCar: _car,
        initialClient: _client,
        onSaved: _showSavedOrder,
      ),
      1 => DesktopHistory(database: db, savedRepair: _savedRepair),
      2 => DesktopDirectory(database: db, onNewOrder: _newOrder),
      3 => DesktopDirectory(
        key: const ValueKey('clients'),
        database: db,
        clients: true,
        onNewOrder: _newOrder,
      ),
      4 => DesktopCalendar(database: db),
      _ => DesktopSettings(
        database: db,
        mode: widget.mode,
        palette: widget.palette,
        appearanceBusy: widget.appearanceBusy,
        appearanceError: widget.appearanceError,
        onAppearanceChanged: widget.onAppearanceChanged,
      ),
    };
    return DesktopFrame(
      section: _section,
      body: body,
      onSelect: (index) {
        if (_section == index) return;
        if (index == 0) {
          _newOrder();
        } else {
          setState(() {
            _section = index;
            _savedRepair = null;
          });
        }
      },
    );
  }
}

class DesktopFrame extends StatelessWidget {
  const DesktopFrame({
    super.key,
    required this.section,
    required this.body,
    required this.onSelect,
  });
  static const destinations = [
    ('Новый заказ', Icons.add_circle_outline),
    ('История', Icons.history),
    ('Машины', Icons.directions_car_outlined),
    ('Клиенты', Icons.people_outline),
    ('Календарь', Icons.calendar_today_outlined),
    ('Настройки', Icons.settings_outlined),
  ];

  final int section;
  final Widget body;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Row(
          children: [
            LayoutBuilder(
              builder: (context, constraints) =>
                  MediaQuery.sizeOf(context).width < 720
                  ? _navigation(context, compact: true)
                  : _navigation(context, compact: false),
            ),
            const VerticalDivider(width: 1),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      destinations[section].$1,
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 16),
                    Expanded(child: body),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _navigation(BuildContext context, {required bool compact}) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surfaceContainer,
      child: SizedBox(
        width: compact ? 58 : 188,
        child: ListView(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 16),
          children: [
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 8),
              leading: const GarageLogo(),
              title: compact
                  ? null
                  : const Text(
                      'Гараж CRM',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
            ),
            const SizedBox(height: 12),
            for (final (index, destination) in destinations.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Tooltip(
                  message: compact ? destination.$1 : '',
                  child: ListTile(
                    dense: true,
                    selected: section == index,
                    selectedTileColor: colors.secondaryContainer,
                    selectedColor: colors.onSecondaryContainer,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(5),
                    ),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                    leading: Icon(
                      destination.$2,
                      semanticLabel: compact ? destination.$1 : null,
                    ),
                    title: compact ? null : Text(destination.$1),
                    onTap: () => onSelect(index),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class DesktopPanel extends StatelessWidget {
  const DesktopPanel({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surface,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: colors.outlineVariant),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Padding(padding: const EdgeInsets.all(16), child: child),
    );
  }
}
