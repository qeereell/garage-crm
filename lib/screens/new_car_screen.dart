import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../models/car.dart';
import '../models/car_catalog.dart';
import '../models/client.dart';
import '../providers/garage_provider.dart';
import '../services/car_database_service.dart';
import '../services/plate_ocr_service.dart';
import '../utils/car_photo_storage.dart';
import '../utils/plate_number_parser.dart';
import '../widgets/car_catalog_pickers.dart';

class NewCarScreen extends StatefulWidget {
  const NewCarScreen({super.key, this.preselectedClientId});

  final int? preselectedClientId;

  @override
  State<NewCarScreen> createState() => _NewCarScreenState();
}

class _NewCarScreenState extends State<NewCarScreen> {
  final _formKey = GlobalKey<FormState>();
  final _picker = ImagePicker();
  final _ocr = PlateOcrService();
  final _plate = TextEditingController();
  final _vin = TextEditingController();
  final _brand = TextEditingController();
  final _model = TextEditingController();
  final _yearController = TextEditingController();
  final _clientSearch = TextEditingController();
  final _clientFocus = FocusNode();
  final _brandFocus = FocusNode();
  final _modelFocus = FocusNode();

  List<Client> _clients = [];
  Client? _selectedClient;
  CarCatalogBrand? _matchedBrand;
  CarCatalogModel? _matchedModel;
  int? _year;
  List<int> _yearOptions = const [];
  String? _photoPath;
  bool _loadingClients = true;
  bool _saving = false;
  bool _scanning = false;
  String? _scanHint;
  bool _scanFailed = false;

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  Future<void> _prepare() async {
    await CarDatabaseService.instance.load();
    await _loadClients();
  }

  @override
  void dispose() {
    _ocr.dispose();
    _plate.dispose();
    _vin.dispose();
    _brand.dispose();
    _model.dispose();
    _yearController.dispose();
    _clientSearch.dispose();
    _clientFocus.dispose();
    _brandFocus.dispose();
    _modelFocus.dispose();
    super.dispose();
  }

  Future<void> _pickBrandFromList() async {
    final result = await showBrandPicker(context);
    if (result == null || !mounted) return;
    _applyBrand(result.brand);
    if (result.model != null) {
      _applyModel(result.model!);
    } else {
      setState(() {
        _matchedModel = null;
        _model.clear();
        _year = null;
        _yearOptions = const [];
        _yearController.clear();
      });
    }
  }

  Future<void> _pickModelFromList() async {
    final brandName = _brand.text.trim();
    if (brandName.isEmpty) return;

    final brand = _matchedBrand ??
        CarDatabaseService.instance.findBrandByName(brandName);
    if (brand == null || brand.models.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Список моделей пуст — введите модель вручную'),
        ),
      );
      return;
    }

    final model = await showModelPicker(context, brand: brand);
    if (model == null || !mounted) return;
    setState(() => _applyModel(model));
  }

  void _applyBrand(CarCatalogBrand brand) {
    setState(() {
      _matchedBrand = brand;
      _brand.text = brand.name;
      _matchedModel = null;
      _model.clear();
      _year = null;
      _yearOptions = const [];
      _yearController.clear();
    });
  }

  void _applyModel(CarCatalogModel model) {
    _matchedModel = model;
    _model.text = model.name;
    _yearOptions = model.suggestedYears;
    if (_yearOptions.isNotEmpty) {
      final current = DateTime.now().year;
      _year = _yearOptions.contains(current) ? current : _yearOptions.first;
      _yearController.text = _year!.toString();
    } else {
      _year = null;
      _yearController.clear();
    }
  }

  void _onBrandTextChanged(String value) {
    final match = CarDatabaseService.instance.findBrandByName(value);
    setState(() {
      _matchedBrand = match;
      if (match == null ||
          (_matchedModel != null &&
              !match.models.any((m) => m.name == _matchedModel!.name))) {
        _matchedModel = null;
        _yearOptions = const [];
      }
    });
  }

  void _onModelTextChanged(String value) {
    final brand = _matchedBrand ??
        CarDatabaseService.instance.findBrandByName(_brand.text);
    CarCatalogModel? match;
    if (brand != null) {
      for (final m in brand.models) {
        if (m.name.toLowerCase() == value.trim().toLowerCase()) {
          match = m;
          break;
        }
      }
    }
    setState(() {
      _matchedModel = match;
      if (match != null) {
        _yearOptions = match.suggestedYears;
        if (_yearOptions.isNotEmpty &&
            (_year == null || !_yearOptions.contains(_year))) {
          final current = DateTime.now().year;
          _year = _yearOptions.contains(current) ? current : _yearOptions.first;
          _yearController.text = _year!.toString();
        }
      } else {
        _yearOptions = const [];
      }
    });
  }

  Future<void> _loadClients() async {
    final repo = context.read<GarageProvider>().repo;
    final clients = await repo.getClients();
    Client? selected;
    if (widget.preselectedClientId != null) {
      for (final c in clients) {
        if (c.id == widget.preselectedClientId) {
          selected = c;
          break;
        }
      }
    }
    if (!mounted) return;
    setState(() {
      _clients = clients;
      _selectedClient = selected;
      _clientSearch.text = selected?.name ?? '';
      _loadingClients = false;
    });
  }

  Future<void> _pickPhoto() async {
    final file = await _picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 1920,
      imageQuality: 85,
    );
    if (file != null) setState(() => _photoPath = file.path);
  }

  Future<void> _startPlateScan() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.photo_camera_outlined, size: 28),
                title: const Text('Сфотографировать'),
                onTap: () => Navigator.pop(ctx, ImageSource.camera),
              ),
              ListTile(
                leading: const Icon(Icons.photo_library_outlined, size: 28),
                title: const Text('Выбрать из галереи'),
                onTap: () => Navigator.pop(ctx, ImageSource.gallery),
              ),
              ListTile(
                leading: const Icon(Icons.keyboard_outlined, size: 28),
                title: const Text('Ввести вручную'),
                onTap: () => Navigator.pop(ctx),
              ),
            ],
          ),
        );
      },
    );

    if (source == null || !mounted) return;

    final file = await _picker.pickImage(
      source: source,
      maxWidth: 1920,
      imageQuality: 90,
    );
    if (file == null || !mounted) return;

    await _recognizePlateFromPath(file.path);
  }

  Future<void> _recognizePlateFromPath(String path) async {
    setState(() {
      _scanning = true;
      _scanHint = null;
      _scanFailed = false;
      _photoPath ??= path;
    });

    final result = await _ocr.recognizeFromFile(path);
    if (!mounted) return;

    setState(() => _scanning = false);

    if (!result.hasPlates) {
      setState(() {
        _scanFailed = true;
        _scanHint = result.errorMessage ??
            'Не удалось распознать номер. Введите вручную.';
      });
      return;
    }

    String? chosen;
    if (result.plates.length == 1) {
      chosen = result.plates.first;
    } else {
      chosen = await showDialog<String>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: const Text('Выберите госномер'),
          children: [
            for (final plate in result.plates)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(ctx, plate),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    plate,
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.2,
                    ),
                  ),
                ),
              ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Ввести вручную'),
            ),
          ],
        ),
      );
    }

    if (!mounted || chosen == null) return;

    _plate.text = chosen;
    setState(() {
      _scanFailed = false;
      _scanHint = 'Номер распознан — проверьте и при необходимости исправьте';
    });

    await _checkDuplicate(chosen);
  }

  Future<void> _checkDuplicate(String plate) async {
    final existing =
        await context.read<GarageProvider>().repo.getCarByPlate(plate);
    if (!mounted || existing == null) return;
    setState(() {
      _scanHint = 'Внимание: госномер $plate уже есть в базе';
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Госномер $plate уже зарегистрирован')),
    );
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate() || _selectedClient == null) {
      if (_selectedClient == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Выберите клиента')),
        );
      }
      return;
    }

    if (_brand.text.trim().isEmpty || _model.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Укажите марку и модель')),
      );
      return;
    }

    final repo = context.read<GarageProvider>().repo;
    final plate = PlateNumberParser.fullPlate(_plate.text) ??
        PlateNumberParser.normalizePlate(_plate.text.trim());
    _plate.text = plate;

    // Канонизируем / добавляем в каталог неизвестные марку и модель.
    final ensured = await CarDatabaseService.instance.ensureBrandAndModel(
      brandName: _brand.text.trim(),
      modelName: _model.text.trim(),
    );
    final brandName = ensured.name;
    final brandId = ensured.id;
    _brand.text = brandName;

    if (!PlateNumberParser.looksLikePlate(plate)) {
      if (!mounted) return;
      final proceed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Необычный госномер'),
          content: Text(
            '«$plate» не похож на стандартный российский номер. Сохранить как есть?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Исправить'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Сохранить'),
            ),
          ],
        ),
      );
      if (proceed != true || !mounted) return;
    }

    final existing = await repo.getCarByPlate(plate);
    if (existing != null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Такой госномер уже есть')),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      final vinText = _vin.text.trim();
      final yearFromField = int.tryParse(_yearController.text.trim());
      final carId = await repo.insertCar(
        Car(
          clientId: _selectedClient!.id!,
          plateNumber: plate,
          brand: brandName,
          model: _model.text.trim(),
          brandId: brandId,
          year: _year ?? yearFromField,
          vin: vinText.isEmpty ? null : vinText.toUpperCase(),
        ),
      );

      if (_photoPath != null) {
        final saved = await CarPhotoStorage.saveForCar(carId, _photoPath!);
        await repo.updateCar(
          (await repo.getCar(carId))!.copyWith(imagePath: saved),
        );
      }

      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Ошибка: $e')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bottom = MediaQuery.viewInsetsOf(context).bottom;

    return Scaffold(
      appBar: AppBar(title: const Text('Новый автомобиль')),
      body: _loadingClients
          ? const Center(child: CircularProgressIndicator())
          : Stack(
              children: [
                Form(
                  key: _formKey,
                  child: ListView(
                    padding: EdgeInsets.fromLTRB(20, 8, 20, 20 + bottom),
                    children: [
                      RawAutocomplete<Client>(
                        textEditingController: _clientSearch,
                        focusNode: _clientFocus,
                        displayStringForOption: (c) => c.name,
                        optionsBuilder: (value) {
                          final q = value.text.trim().toLowerCase();
                          if (q.isEmpty) return _clients;
                          return _clients.where(
                            (c) =>
                                c.name.toLowerCase().contains(q) ||
                                (c.phone ?? '').contains(q),
                          );
                        },
                        onSelected: (c) => setState(() => _selectedClient = c),
                        fieldViewBuilder:
                            (ctx, controller, focusNode, onSubmitted) {
                          return TextFormField(
                            controller: controller,
                            focusNode: focusNode,
                            decoration: InputDecoration(
                              labelText: 'Клиент *',
                              prefixIcon: const Icon(Icons.person_search),
                              border: const OutlineInputBorder(),
                              suffixIcon: _selectedClient != null
                                  ? Icon(
                                      Icons.check_circle,
                                      color: scheme.primary,
                                    )
                                  : null,
                            ),
                            validator: (_) => _selectedClient == null
                                ? 'Выберите клиента'
                                : null,
                            onChanged: (_) {
                              if (_selectedClient != null) {
                                setState(() => _selectedClient = null);
                              }
                            },
                          );
                        },
                        optionsViewBuilder: (ctx, onSelected, options) {
                          return Align(
                            alignment: Alignment.topLeft,
                            child: Material(
                              elevation: 4,
                              child: ConstrainedBox(
                                constraints:
                                    const BoxConstraints(maxHeight: 200),
                                child: ListView.builder(
                                  shrinkWrap: true,
                                  itemCount: options.length,
                                  itemBuilder: (ctx, i) {
                                    final c = options.elementAt(i);
                                    return ListTile(
                                      title: Text(c.name),
                                      subtitle: Text(c.phone ?? ''),
                                      onTap: () => onSelected(c),
                                    );
                                  },
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: 16),
                      _PhotoBlock(
                        photoPath: _photoPath,
                        onPick: _pickPhoto,
                        onRemove: () => setState(() => _photoPath = null),
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _plate,
                        textCapitalization: TextCapitalization.characters,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1,
                        ),
                        decoration: InputDecoration(
                          labelText: 'Госномер *',
                          border: const OutlineInputBorder(),
                          suffixIcon: IconButton(
                            tooltip: 'Сфотографировать номер',
                            icon: const Icon(Icons.document_scanner_outlined),
                            onPressed: _scanning ? null : _startPlateScan,
                          ),
                        ),
                        validator: (v) => (v == null || v.trim().isEmpty)
                            ? 'Обязательно'
                            : null,
                        onChanged: (_) {
                          if (_scanHint != null || _scanFailed) {
                            setState(() {
                              _scanHint = null;
                              _scanFailed = false;
                            });
                          }
                        },
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        height: 52,
                        child: OutlinedButton.icon(
                          onPressed: _scanning ? null : _startPlateScan,
                          icon: const Icon(Icons.photo_camera_outlined),
                          label: const Text('Сфотографировать номер'),
                        ),
                      ),
                      if (_scanFailed) ...[
                        const SizedBox(height: 8),
                        SizedBox(
                          height: 48,
                          child: TextButton.icon(
                            onPressed: _scanning ? null : _startPlateScan,
                            icon: const Icon(Icons.refresh),
                            label: const Text('Повторить сканирование'),
                          ),
                        ),
                      ],
                      if (_scanHint != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          _scanHint!,
                          style: TextStyle(
                            color: _scanFailed
                                ? scheme.error
                                : scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _vin,
                        textCapitalization: TextCapitalization.characters,
                        maxLength: 17,
                        decoration: const InputDecoration(
                          labelText: 'VIN',
                          hintText: 'Необязательно',
                          border: OutlineInputBorder(),
                          counterText: '',
                        ),
                      ),
                      const SizedBox(height: 12),
                      RawAutocomplete<CarCatalogBrand>(
                        textEditingController: _brand,
                        focusNode: _brandFocus,
                        displayStringForOption: (b) => b.name,
                        optionsBuilder: (value) {
                          return CarDatabaseService.instance
                              .searchBrands(value.text)
                              .take(12);
                        },
                        onSelected: (b) {
                          _applyBrand(b);
                          CarDatabaseService.instance.rememberBrand(b);
                        },
                        fieldViewBuilder:
                            (context, controller, focusNode, onSubmit) {
                          return TextFormField(
                            controller: controller,
                            focusNode: focusNode,
                            textCapitalization: TextCapitalization.words,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                            decoration: InputDecoration(
                              labelText: 'Марка *',
                              hintText: 'Начните вводить или выберите',
                              border: const OutlineInputBorder(),
                              suffixIcon: IconButton(
                                tooltip: 'Список марок',
                                icon: const Icon(Icons.arrow_drop_down),
                                onPressed: _pickBrandFromList,
                              ),
                            ),
                            validator: (v) => (v == null || v.trim().isEmpty)
                                ? 'Обязательно'
                                : null,
                            onChanged: _onBrandTextChanged,
                          );
                        },
                        optionsViewBuilder: (context, onSelected, options) {
                          return _AutocompleteOptions<CarCatalogBrand>(
                            options: options,
                            onSelected: onSelected,
                            titleBuilder: (b) => '${b.flagEmoji} ${b.name}',
                            subtitleBuilder: (b) => b.country,
                          );
                        },
                      ),
                      const SizedBox(height: 12),
                      RawAutocomplete<CarCatalogModel>(
                        textEditingController: _model,
                        focusNode: _modelFocus,
                        displayStringForOption: (m) => m.name,
                        optionsBuilder: (value) {
                          final brandName = _brand.text.trim();
                          if (brandName.isEmpty) {
                            return const Iterable<CarCatalogModel>.empty();
                          }
                          return CarDatabaseService.instance
                              .searchModels(brandName, value.text)
                              .take(12);
                        },
                        onSelected: (m) => setState(() => _applyModel(m)),
                        fieldViewBuilder:
                            (context, controller, focusNode, onSubmit) {
                          return TextFormField(
                            controller: controller,
                            focusNode: focusNode,
                            enabled: _brand.text.trim().isNotEmpty,
                            textCapitalization: TextCapitalization.words,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                            decoration: InputDecoration(
                              labelText: 'Модель *',
                              hintText: _brand.text.trim().isEmpty
                                  ? 'Сначала укажите марку'
                                  : 'Начните вводить или выберите',
                              border: const OutlineInputBorder(),
                              suffixIcon: IconButton(
                                tooltip: 'Список моделей',
                                icon: const Icon(Icons.arrow_drop_down),
                                onPressed: _brand.text.trim().isEmpty
                                    ? null
                                    : _pickModelFromList,
                              ),
                            ),
                            validator: (v) => (v == null || v.trim().isEmpty)
                                ? 'Обязательно'
                                : null,
                            onChanged: _onModelTextChanged,
                          );
                        },
                        optionsViewBuilder: (context, onSelected, options) {
                          return _AutocompleteOptions<CarCatalogModel>(
                            options: options,
                            onSelected: onSelected,
                            titleBuilder: (m) => m.name,
                            subtitleBuilder: (m) => m.years.isEmpty
                                ? m.body
                                : '${m.years}${m.body.isEmpty ? '' : ' • ${m.body}'}',
                          );
                        },
                      ),
                      const SizedBox(height: 12),
                      if (_yearOptions.isNotEmpty)
                        DropdownButtonFormField<int>(
                          key: ValueKey('year_$_year'),
                          initialValue:
                              _year != null && _yearOptions.contains(_year)
                                  ? _year
                                  : null,
                          decoration: const InputDecoration(
                            labelText: 'Год',
                            border: OutlineInputBorder(),
                          ),
                          items: [
                            for (final y in _yearOptions)
                              DropdownMenuItem(value: y, child: Text('$y')),
                          ],
                          onChanged: (v) {
                            setState(() {
                              _year = v;
                              _yearController.text = v?.toString() ?? '';
                            });
                          },
                        )
                      else
                        TextFormField(
                          controller: _yearController,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          decoration: const InputDecoration(
                            labelText: 'Год',
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (v) {
                            _year = int.tryParse(v.trim());
                          },
                        ),
                      const SizedBox(height: 24),
                      SizedBox(
                        height: 56,
                        child: FilledButton(
                          onPressed: _saving || _scanning ? null : _save,
                          child: _saving
                              ? const CircularProgressIndicator(strokeWidth: 2)
                              : const Text(
                                  'Сохранить',
                                  style: TextStyle(fontSize: 18),
                                ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (_scanning)
                  ColoredBox(
                    color: Colors.black54,
                    child: Center(
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.all(28),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const CircularProgressIndicator(),
                              const SizedBox(height: 16),
                              Text(
                                'Сканирую номер...',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

class _AutocompleteOptions<T extends Object> extends StatelessWidget {
  const _AutocompleteOptions({
    required this.options,
    required this.onSelected,
    required this.titleBuilder,
    required this.subtitleBuilder,
  });

  final Iterable<T> options;
  final AutocompleteOnSelected<T> onSelected;
  final String Function(T) titleBuilder;
  final String Function(T) subtitleBuilder;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Align(
      alignment: Alignment.topLeft,
      child: Material(
        elevation: 6,
        borderRadius: BorderRadius.circular(12),
        color: scheme.surfaceContainerHigh,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 240, maxWidth: 420),
          child: ListView.builder(
            padding: EdgeInsets.zero,
            shrinkWrap: true,
            itemCount: options.length,
            itemBuilder: (context, index) {
              final option = options.elementAt(index);
              final subtitle = subtitleBuilder(option);
              return ListTile(
                dense: true,
                title: Text(titleBuilder(option)),
                subtitle: subtitle.isEmpty ? null : Text(subtitle),
                onTap: () => onSelected(option),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _PhotoBlock extends StatelessWidget {
  const _PhotoBlock({
    required this.photoPath,
    required this.onPick,
    required this.onRemove,
  });

  final String? photoPath;
  final VoidCallback onPick;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final has = photoPath != null && File(photoPath!).existsSync();

    return Row(
      children: [
        Material(
          color: scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPick,
            child: SizedBox(
              width: 56,
              height: 56,
              child: has
                  ? Image.file(File(photoPath!), fit: BoxFit.cover)
                  : Icon(
                      Icons.add_a_photo_outlined,
                      color: scheme.primary,
                      size: 26,
                    ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            has ? 'Фото выбрано' : 'Добавить фото (необязательно)',
            style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
          ),
        ),
        if (has)
          IconButton(
            tooltip: 'Удалить фото',
            onPressed: onRemove,
            icon: const Icon(Icons.close),
          ),
      ],
    );
  }
}
