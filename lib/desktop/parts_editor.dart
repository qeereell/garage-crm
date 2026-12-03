import 'package:flutter/material.dart';

import '../models/repair_part.dart';
import 'desktop_fields.dart';

class PartDraft {
  PartDraft([RepairPart? part])
    : name = TextEditingController(text: part?.name),
      article = TextEditingController(text: part?.articleNumber),
      purchase = TextEditingController(
        text: part?.purchasePrice.toStringAsFixed(2),
      ),
      price = TextEditingController(text: part?.clientPrice.toStringAsFixed(2));

  final TextEditingController name, article, purchase, price;

  RepairPart toPart() => RepairPart(
    repairId: 0,
    name: name.text.trim(),
    articleNumber: article.text.trim().isEmpty ? null : article.text.trim(),
    purchasePrice: purchase.text.trim().isEmpty
        ? 0
        : parsePrice(purchase.text)!,
    clientPrice: parsePrice(price.text)!,
  );

  void dispose() {
    name.dispose();
    article.dispose();
    purchase.dispose();
    price.dispose();
  }
}

class PartsEditor extends StatelessWidget {
  const PartsEditor({
    super.key,
    required this.parts,
    required this.enabled,
    required this.onAdd,
    required this.onRemove,
  });

  final List<PartDraft> parts;
  final bool enabled;
  final VoidCallback onAdd;
  final ValueChanged<PartDraft> onRemove;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Text('Запчасти', style: TextStyle(fontWeight: FontWeight.w700)),
      for (final (index, row) in parts.indexed)
        Padding(
          key: ObjectKey(row),
          padding: const EdgeInsets.only(top: 12),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(child: Text('Запчасть ${index + 1}')),
                  IconButton(
                    onPressed: enabled ? () => onRemove(row) : null,
                    tooltip: 'Убрать запчасть',
                    icon: const Icon(Icons.remove_circle_outline),
                  ),
                ],
              ),
              pairedFields(
                _field(row.name, 'Название запчасти', requiredText),
                _field(row.article, 'Артикул'),
              ),
              const SizedBox(height: 8),
              pairedFields(
                _field(
                  row.purchase,
                  'Закупка, ₽',
                  (value) =>
                      (value ?? '').trim().isEmpty || parsePrice(value) != null
                      ? null
                      : 'Проверьте сумму',
                ),
                _field(
                  row.price,
                  'Цена клиенту, ₽',
                  (value) =>
                      parsePrice(value) == null ? 'Проверьте сумму' : null,
                ),
              ),
            ],
          ),
        ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: enabled ? onAdd : null,
          icon: const Icon(Icons.add),
          label: const Text('Добавить запчасть'),
        ),
      ),
    ],
  );

  Widget _field(
    TextEditingController controller,
    String label, [
    String? Function(String?)? validator,
  ]) => TextFormField(
    controller: controller,
    enabled: enabled,
    validator: validator,
    decoration: InputDecoration(labelText: label),
  );
}
