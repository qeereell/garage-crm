import 'dart:async';

import 'package:flutter/material.dart';

import '../database/database_helper.dart';
import '../models/car.dart';
import '../models/client.dart';
import '../models/repair.dart';
import '../models/repair_work.dart';
import '../models/search_result.dart';
import '../services/car_database_service.dart';
import '../utils/formatters.dart';
import '../utils/plate_number_parser.dart';
import 'desktop_app.dart';
import 'desktop_fields.dart';
import 'parts_editor.dart';

class DesktopOrder extends StatefulWidget {
  const DesktopOrder({
    super.key,
    required this.database,
    required this.onSaved,
    this.onTrainingSelection,
    this.trainingTargets,
    this.initialCar,
    this.initialClient,
  });

  final DatabaseHelper database;
  final ValueChanged<int> onSaved;
  final Map<String, GlobalKey>? trainingTargets;
  final ValueChanged<Car?>? onTrainingSelection;
  final Car? initialCar;
  final Client? initialClient;

  @override
  State<DesktopOrder> createState() => _DesktopOrderState();
}

class _DesktopOrderState extends State<DesktopOrder> {
  final _form = GlobalKey<FormState>();
  final _search = TextEditingController();
  final _plate = TextEditingController();
  final _brand = TextEditingController();
  final _model = TextEditingController();
  final _brandFocus = FocusNode();
  final _modelFocus = FocusNode();
  final _mileage = TextEditingController();
  final _works = TextEditingController();
  final _workFocus = FocusNode();
  final _parts = <PartDraft>[];
  final _price = TextEditingController();
  final _note = TextEditingController();
  final _date = TextEditingController(
    text: formatDate(orderDate(DateTime.now())),
  );
  final _clientName = TextEditingController();
  final _phone = TextEditingController();
  final _catalog = CarDatabaseService.instance;
  final _requestId = newRequestId();

  Timer? _timer;
  int _revision = 0;
  bool _searching = false;
  bool _saving = false;
  bool _addingContact = false;
  bool _creatingCar = false;
  bool _loadingVisit = false;
  SearchResult? _results;
  Car? _car;
  Client? _client;
  Client? _sourceClient;
  Repair? _lastVisit;
  List<Car> _clientCars = [];
  String? _error;

  @override
  void initState() {
    super.initState();
    final car = widget.initialCar;
    final client = widget.initialClient;
    if (car != null) {
      _chooseCar(car);
    } else if (client != null) {
      _chooseClient(client);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _brandFocus.dispose();
    _modelFocus.dispose();
    _workFocus.dispose();
    for (final part in _parts) {
      part.dispose();
    }
    for (final controller in [
      _search,
      _plate,
      _brand,
      _model,
      _mileage,
      _works,
      _price,
      _note,
      _date,
      _clientName,
      _phone,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  void _searchChanged(String value) {
    widget.onTrainingSelection?.call(null);
    _timer?.cancel();
    final revision = ++_revision;
    setState(() {
      _error = null;
      _searching = value.trim().isNotEmpty;
      _results = null;
      _client = _sourceClient;
      _car = null;
      _creatingCar = false;
      _lastVisit = null;
      _loadingVisit = false;
      _clientCars = [];
    });
    if (!_searching) return;
    _timer = Timer(
      const Duration(milliseconds: 170),
      () => _lookup(value, revision),
    );
  }

  Future<void> _lookup(String value, int revision) async {
    try {
      final results = await widget.database.searchDesktop(value);
      if (!mounted || revision != _revision) return;
      final plate = PlateNumberParser.desktopPlate(value);
      final exact = plate != null
          ? results.cars
                .where((item) => item.car.plateNumber == plate)
                .firstOrNull
          : null;
      setState(() {
        _results = results;
        _searching = false;
      });
      if (exact != null) await _chooseCar(exact.car, keepResults: true);
    } catch (_) {
      if (!mounted || revision != _revision) return;
      setState(() {
        _searching = false;
        _error = 'Не удалось выполнить поиск. Попробуйте ещё раз.';
      });
    }
  }

  Future<void> _chooseCar(Car car, {bool keepResults = false}) async {
    _timer?.cancel();
    final revision = ++_revision;
    final pendingPlate = PlateNumberParser.fullPlate(_search.text);
    final storedPlate = PlateNumberParser.plateSearchKey(car.plateNumber);
    final legacyBase = PlateNumberParser.legacyBase(car.plateNumber);
    setState(() {
      _car = car;
      _creatingCar = false;
      _addingContact = false;
      _loadingVisit = true;
      _lastVisit = null;
      _searching = false;
      _error = null;
      if (!keepResults) _results = null;
      _clientCars = [];
      _plate.text =
          pendingPlate != null &&
              storedPlate == legacyBase &&
              PlateNumberParser.legacyBase(pendingPlate) == legacyBase
          ? pendingPlate
          : car.plateNumber;
      _search.text = _plate.text;
    });
    try {
      final clientId = car.clientId;
      final client = clientId == null
          ? _sourceClient
          : await widget.database.getClient(clientId);
      final last = await widget.database.getLastRepair(car.id!);
      if (!mounted || revision != _revision) return;
      setState(() {
        _client = client;
        _lastVisit = last;
        _loadingVisit = false;
      });
      widget.onTrainingSelection?.call(car);
    } catch (_) {
      if (!mounted || revision != _revision) return;
      setState(() {
        _loadingVisit = false;
        _error = 'Не удалось загрузить карточку. Выберите машину ещё раз.';
        _car = null;
      });
    }
  }

  Future<void> _chooseClient(Client client) async {
    _timer?.cancel();
    final revision = ++_revision;
    setState(() {
      _client = client;
      _sourceClient = client;
      _addingContact = false;
      _results = null;
      _searching = false;
      _error = null;
      _search.clear();
      _car = null;
      _creatingCar = false;
      _lastVisit = null;
      _loadingVisit = false;
      _clientCars = [];
    });
    try {
      final cars = await widget.database.getCarsByClientId(client.id!);
      if (!mounted || revision != _revision) return;
      setState(() => _clientCars = cars);
    } catch (_) {
      if (!mounted || revision != _revision) return;
      setState(() => _error = 'Не удалось загрузить машины клиента.');
    }
  }

  Future<void> _selectOrderClient() async {
    final chosen = await showDialog<Client>(
      context: context,
      builder: (context) => _OrderClientDialog(
        database: widget.database,
        selectedId: _client?.id,
      ),
    );
    if (!mounted || chosen == null) return;
    setState(() {
      _client = chosen;
      _addingContact = false;
      _error = null;
    });
  }

  void _newCar() {
    setState(() {
      _results = null;
      _error = null;
      _creatingCar = true;
      _plate.text = PlateNumberParser.desktopPlate(_search.text) ?? '';
    });
    unawaited(_loadCatalog());
  }

  Future<void> _loadCatalog() async {
    try {
      await _catalog.load();
      if (mounted) setState(() {});
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Каталог недоступен. Введите марку и модель вручную.',
        );
      }
    }
  }

  Future<void> _save() async {
    if (_saving || _loadingVisit) return;
    if (!(_form.currentState?.validate() ?? false)) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final mileage = int.parse(_mileage.text.trim());
      final previous = _lastVisit?.mileage;
      if (previous != null && mileage < previous) {
        final accepted = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Проверьте пробег'),
            content: Text(
              'Текущий пробег $mileage км меньше предыдущего ($previous км). Сохранить?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Исправить'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Сохранить'),
              ),
            ],
          ),
        );
        if (accepted != true || !mounted) return;
      }

      final car = Car(
        id: _car?.id,
        clientId: _client?.id,
        plateNumber: _plate.text,
        brand: _car?.brand ?? _brand.text.trim(),
        model: _car?.model ?? _model.text.trim(),
      );
      final id = await widget.database.saveDesktopOrder(
        requestId: _requestId,
        car: car,
        newClient: _addingContact
            ? Client(
                name: _clientName.text.trim(),
                phone: contactPhone(_phone.text),
                createdAt: DateTime.now().toIso8601String(),
              )
            : null,
        repair: Repair(
          carId: car.id ?? 0,
          date: orderDate(parseOrderDate(_date.text)!),
          mileage: mileage,
          notes: _note.text.trim().isEmpty ? null : _note.text.trim(),
        ),
        works: [
          RepairWork(
            repairId: 0,
            description: _works.text.trim(),
            price: parsePrice(_price.text)!,
          ),
        ],
        parts: _parts.map((part) => part.toPart()).toList(),
      );
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      if (_creatingCar && widget.onTrainingSelection == null) {
        unawaited(_rememberModel(car, messenger));
      }
      widget.onSaved(id);
      messenger.showSnackBar(const SnackBar(content: Text('Заказ сохранён')));
    } on StateError catch (error) {
      if (mounted) setState(() => _error = error.message.toString());
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Не удалось сохранить заказ. Повторите попытку.',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _rememberModel(Car car, ScaffoldMessengerState messenger) async {
    try {
      await _catalog.load();
      await _catalog.ensureBrandAndModel(
        brandName: car.brand,
        modelName: car.model,
      );
    } catch (_) {
      if (messenger.mounted) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text(
              'Заказ сохранён. Не удалось обновить подсказки каталога.',
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.only(bottom: 12),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final search = DesktopPanel(child: _searchPane());
        final form = DesktopPanel(child: _buildForm());
        if (constraints.maxWidth < 720) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [search, const SizedBox(height: 16), form],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 4, child: search),
            const SizedBox(width: 16),
            Expanded(flex: 6, child: form),
          ],
        );
      },
    ),
  );

  Widget _searchPane() {
    final results = _results;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key:
              widget.trainingTargets?['search'] ??
              const Key('desktop-order-search'),
          autofocus: widget.initialCar == null,
          controller: _search,
          enabled: !_saving,
          onChanged: _searchChanged,
          decoration: InputDecoration(
            labelText: 'Машина или клиент',
            hintText: 'Госномер, марка, модель, имя, телефон',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: _searching
                ? const Padding(
                    padding: EdgeInsets.all(14),
                    child: SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : null,
          ),
        ),
        if (results != null && results.cars.isNotEmpty) ...[
          _heading('Машины'),
          for (final entry in results.cars) _carRow(entry.car),
        ],
        if (results != null && results.clients.isNotEmpty) ...[
          _heading('Клиенты'),
          for (final client in results.clients)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text(client.name),
              subtitle: client.phone == null ? null : Text(client.phone!),
              onTap: _saving ? null : () => _chooseClient(client),
            ),
        ],
        if (_clientCars.isNotEmpty) ...[
          _heading('Машины клиента · ${_client?.name ?? ''}'),
          for (final car in _clientCars) _carRow(car),
        ],
        if (results != null && results.clients.isEmpty && results.cars.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 12),
            child: Text('Ничего не найдено'),
          ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: _saving || _searching || _creatingCar || _car != null
              ? null
              : _newCar,
          icon: const Icon(Icons.add),
          label: const Text('Создать машину'),
        ),
      ],
    );
  }

  Widget _carRow(Car car) => ListTile(
    dense: true,
    contentPadding: EdgeInsets.zero,
    selected: _car?.id == car.id,
    title: Text(car.plateNumber),
    subtitle: Text(car.title),
    onTap: _saving ? null : () => _chooseCar(car),
  );

  Widget _heading(String label) => Padding(
    padding: const EdgeInsets.only(top: 16),
    child: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
  );

  Widget _buildForm() {
    final car = _car;
    final last = _lastVisit;
    if (car == null && !_creatingCar) {
      return Text(_error ?? 'Данные заказа появятся после выбора машины.');
    }
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            car?.title ?? 'Новая машина',
            key: widget.trainingTargets?['car'],
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 12),
          _field(
            _plate,
            'Госномер',
            readOnly:
                car != null &&
                PlateNumberParser.legacyBase(car.plateNumber) !=
                    PlateNumberParser.plateSearchKey(car.plateNumber),
            validator: (value) =>
                PlateNumberParser.desktopPlate(value ?? '') == null
                ? 'Введите номер буквами и цифрами'
                : null,
          ),
          if (_creatingCar) ...[
            const SizedBox(height: 12),
            pairedFields(_brandField(), _modelField()),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                _client == null
                    ? 'Контакт по желанию'
                    : 'Клиент · ${_client!.name}',
              ),
              TextButton(
                onPressed: _saving || _loadingVisit ? null : _selectOrderClient,
                child: Text(
                  _client == null ? 'Выбрать клиента' : 'Изменить клиента',
                ),
              ),
              TextButton(
                onPressed: _saving || _loadingVisit
                    ? null
                    : () => setState(() {
                        _addingContact = !_addingContact;
                      }),
                child: Text(
                  _addingContact ? 'Отменить добавление' : 'Добавить клиента',
                ),
              ),
            ],
          ),
          if (_addingContact)
            pairedFields(
              _field(_clientName, 'Имя клиента', validator: requiredText),
              ContactPhoneField(controller: _phone, enabled: !_saving),
            ),
          if (!_loadingVisit &&
              car != null &&
              (_addingContact ||
                  (car.clientId != null && car.clientId != _client?.id)))
            Text(
              'Клиент автомобиля изменится после сохранения заказа.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          if (_loadingVisit) const LinearProgressIndicator(),
          if (last != null) ...[
            const Divider(height: 24),
            Text(
              'Последний визит · ${formatDate(last.date)}'
              '${last.mileage == null ? '' : ' · ${last.mileage} км'}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            if (last.works.isNotEmpty)
              Text(last.works.map((work) => work.description).join(' · ')),
            if (last.notes?.trim().isNotEmpty ?? false)
              Text('Заметка · ${last.notes}'),
          ],
          const SizedBox(height: 16),
          pairedFields(
            _field(
              _mileage,
              'Текущий пробег, км',
              validator: (value) {
                final mileage = int.tryParse((value ?? '').trim());
                return mileage == null || mileage < 0
                    ? 'Укажите пробег целым числом'
                    : null;
              },
            ),
            OrderDateField(
              key: widget.trainingTargets?['date'],
              controller: _date,
              enabled: !_saving,
            ),
          ),
          const SizedBox(height: 12),
          Autocomplete<String>(
            key: widget.trainingTargets?['works'],
            textEditingController: _works,
            focusNode: _workFocus,
            optionsBuilder: (value) => widget.database.suggestWorks(value.text),
            fieldViewBuilder: (context, input, node, submit) => TextFormField(
              controller: input,
              focusNode: node,
              enabled: !_saving,
              maxLines: 2,
              validator: requiredText,
              decoration: const InputDecoration(
                labelText: 'Выполненные работы',
              ),
            ),
          ),
          const SizedBox(height: 12),
          _field(_note, 'Заметка на следующий визит', lines: 2),
          const SizedBox(height: 12),
          _field(
            _price,
            'Стоимость работ, ₽',
            validator: (value) => parsePrice(value) == null
                ? 'Укажите сумму, например 3200,50'
                : null,
          ),
          const SizedBox(height: 16),
          PartsEditor(
            key: widget.trainingTargets?['parts'],
            parts: _parts,
            enabled: !_saving,
            onAdd: () => setState(() => _parts.add(PartDraft())),
            onRemove: (part) {
              setState(() => _parts.remove(part));
              WidgetsBinding.instance.addPostFrameCallback(
                (_) => part.dispose(),
              );
            },
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(
              key: widget.trainingTargets?['save'],
              onPressed: _saving || _loadingVisit ? null : _save,
              child: Text(_saving ? 'Сохраняем…' : 'Сохранить заказ'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    String? Function(String?)? validator,
    int lines = 1,
    bool readOnly = false,
  }) => TextFormField(
    key: widget.trainingTargets?[label],
    controller: controller,
    enabled: !_saving,
    readOnly: readOnly,
    maxLines: lines,
    validator: validator,
    decoration: InputDecoration(labelText: label),
  );

  Widget _brandField() => Autocomplete<({String brand, String? model})>(
    textEditingController: _brand,
    focusNode: _brandFocus,
    displayStringForOption: (option) => option.model == null
        ? option.brand
        : '${option.brand} · ${option.model}',
    optionsBuilder: (value) async {
      final query = value.text.trim();
      if (query.isEmpty) return const [];
      try {
        await _catalog.load();
      } catch (_) {
        return const [];
      }
      final brands = _catalog.searchBrands(query, prefixOnly: true);
      if (brands.isNotEmpty) {
        return brands.take(8).map((brand) => (brand: brand.name, model: null));
      }
      return _catalog.searchModelPairs(query).take(8);
    },
    onSelected: (option) {
      if (option.model == null) return;
      _brand.value = TextEditingValue(
        text: option.brand,
        selection: TextSelection.collapsed(offset: option.brand.length),
      );
      _model.text = option.model!;
    },
    fieldViewBuilder: (context, input, node, submit) =>
        _catalogInput(input, node, submit, 'Марка'),
  );

  Widget _modelField() => Autocomplete<String>(
    textEditingController: _model,
    focusNode: _modelFocus,
    optionsBuilder: (value) => _catalog
        .searchModels(_brand.text, value.text)
        .map((model) => model.name)
        .take(8),
    fieldViewBuilder: (context, input, node, submit) =>
        _catalogInput(input, node, submit, 'Модель'),
  );

  Widget _catalogInput(
    TextEditingController input,
    FocusNode node,
    VoidCallback submit,
    String label,
  ) => TextFormField(
    controller: input,
    focusNode: node,
    enabled: !_saving,
    onFieldSubmitted: (_) => submit(),
    validator: requiredText,
    decoration: InputDecoration(labelText: label),
  );
}

class _OrderClientDialog extends StatefulWidget {
  const _OrderClientDialog({required this.database, required this.selectedId});

  final DatabaseHelper database;
  final int? selectedId;

  @override
  State<_OrderClientDialog> createState() => _OrderClientDialogState();
}

class _OrderClientDialogState extends State<_OrderClientDialog> {
  Timer? _timer;
  Future<SearchResult>? _results;

  @override
  void initState() {
    super.initState();
    _results = widget.database.searchDesktop('');
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _search(String query) {
    _timer?.cancel();
    setState(() => _results = null);
    _timer = Timer(const Duration(milliseconds: 170), () {
      final results = widget.database.searchDesktop(query);
      setState(() {
        _results = results;
      });
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Выбор клиента'),
    content: SizedBox(
      width: 440,
      height: 300,
      child: Column(
        children: [
          TextField(
            autofocus: true,
            onChanged: _search,
            decoration: const InputDecoration(
              labelText: 'Имя или телефон клиента',
              prefixIcon: Icon(Icons.search),
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: FutureBuilder<SearchResult>(
              future: _results,
              builder: (context, snapshot) {
                if (_results == null ||
                    snapshot.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return const Center(
                    child: Text('Не удалось выполнить поиск. Измените запрос.'),
                  );
                }
                final clients = snapshot.requireData.clients;
                if (clients.isEmpty) {
                  return const Center(child: Text('Клиенты не найдены'));
                }
                return ListView.builder(
                  itemCount: clients.length,
                  itemBuilder: (context, index) {
                    final client = clients[index];
                    return ListTile(
                      selected: client.id == widget.selectedId,
                      title: Text(client.name),
                      subtitle: client.phone == null
                          ? null
                          : Text(client.phone!),
                      onTap: () => Navigator.pop(context, client),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Отмена'),
      ),
    ],
  );
}
