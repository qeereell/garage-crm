import 'package:flutter/material.dart';

import '../database/database_helper.dart';
import '../models/repair.dart';
import '../models/repair_work.dart';
import '../utils/formatters.dart';
import 'desktop_fields.dart';
import 'parts_editor.dart';

class RepairEditor extends StatefulWidget {
  const RepairEditor({super.key, required this.database, required this.repair});

  final DatabaseHelper database;
  final Repair repair;

  @override
  State<RepairEditor> createState() => _RepairEditorState();
}

class _RepairEditorState extends State<RepairEditor> {
  final _form = GlobalKey<FormState>();
  late final _date = TextEditingController(
    text: formatDate(widget.repair.date),
  );
  late final _mileage = TextEditingController(
    text: widget.repair.mileage?.toString(),
  );
  late final _notes = TextEditingController(text: widget.repair.notes);
  late final _lines = widget.repair.works.map(_EditLine.new).toList();
  late final _parts = widget.repair.parts.map(PartDraft.new).toList();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _date.dispose();
    _mileage.dispose();
    _notes.dispose();
    for (final line in _lines) {
      line.dispose();
    }
    for (final part in _parts) {
      part.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !(_form.currentState?.validate() ?? false)) return;
    setState(() {
      _error = null;
      _saving = true;
    });
    final notes = _notes.text.trim();
    final work = _lines
        .map(
          (line) => RepairWork(
            repairId: widget.repair.id!,
            description: line.description.text.trim(),
            price: parsePrice(line.price.text)!,
          ),
        )
        .toList();
    try {
      await widget.database.updateRepair(
        Repair(
          id: widget.repair.id,
          carId: widget.repair.carId,
          date: orderDate(parseOrderDate(_date.text)!),
          mileage: int.tryParse(_mileage.text.trim()),
          notes: notes.isEmpty ? null : notes,
          createdAt: widget.repair.createdAt,
        ),
        works: work,
        parts: _parts.map((part) => part.toPart()).toList(),
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'Не удалось сохранить изменения.';
        });
      }
    }
  }

  Widget _field(
    TextEditingController controller,
    String name, {
    String? Function(String?)? validator,
  }) => TextFormField(
    enabled: !_saving,
    controller: controller,
    validator: validator,
    decoration: InputDecoration(labelText: name),
  );

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: AlertDialog(
      title: const Text('Редактировать заказ'),
      content: SizedBox(
        width: 540,
        height: MediaQuery.sizeOf(context).height * 0.53,
        child: SingleChildScrollView(
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                pairedFields(
                  OrderDateField(controller: _date, enabled: !_saving),
                  _field(
                    _mileage,
                    'Пробег, км',
                    validator: (value) {
                      final text = value?.trim() ?? '';
                      if (text.isEmpty) return null;
                      final n = int.tryParse(text);
                      return n == null || n < 0 ? 'Укажите целое число' : null;
                    },
                  ),
                ),
                for (final line in _lines) ...[
                  const SizedBox(height: 12),
                  pairedFields(
                    _field(
                      line.description,
                      'Выполненная работа',
                      validator: requiredText,
                    ),
                    _field(
                      line.price,
                      'Стоимость, ₽',
                      validator: (value) =>
                          parsePrice(value) == null ? 'Введите сумму' : null,
                    ),
                  ),
                ],
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: _saving
                        ? null
                        : () => setState(() => _lines.add(_EditLine(null))),
                    icon: const Icon(Icons.add),
                    label: const Text('Добавить работу'),
                  ),
                ),
                _field(_notes, 'Заметка на следующий визит'),
                const SizedBox(height: 16),
                PartsEditor(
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
                if (_error != null) Text(_error!),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Отмена'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: const Text('Сохранить изменения'),
        ),
      ],
    ),
  );
}

class _EditLine {
  _EditLine(RepairWork? work)
    : description = TextEditingController(text: work?.description),
      price = TextEditingController(
        text: work?.price.toStringAsFixed(2).replaceAll('.', ','),
      );

  final TextEditingController description;
  final TextEditingController price;

  void dispose() {
    description.dispose();
    price.dispose();
  }
}
