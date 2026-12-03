import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../utils/formatters.dart';

String orderDate(DateTime date) => date.toIso8601String().substring(0, 10);

String newRequestId() {
  final random = Random.secure();
  return List.generate(
    4,
    (_) => random.nextInt(1 << 32).toRadixString(16).padLeft(8, '0'),
  ).join();
}

DateTime? parseOrderDate(String? value) {
  final parts = (value ?? '').trim().split('.');
  if (parts.length != 3 || parts.any((part) => int.tryParse(part) == null)) {
    return null;
  }
  final (day, month, year) = (
    int.parse(parts[0]),
    int.parse(parts[1]),
    int.parse(parts[2]),
  );
  if (year < 1900 || year > 2200) return null;
  final date = DateTime(year, month, day);
  return date.day == day && date.month == month ? date : null;
}

class OrderDateField extends StatelessWidget {
  const OrderDateField({
    super.key,
    required this.controller,
    required this.enabled,
  });

  final TextEditingController controller;
  final bool enabled;

  Future<void> _pickDate(BuildContext context) async {
    final chosen = await showDatePicker(
      context: context,
      initialDate: parseOrderDate(controller.text) ?? DateTime.now(),
      firstDate: DateTime(1900),
      lastDate: DateTime(2200, 12, 31),
      helpText: 'Дата выполнения',
      cancelText: 'Отмена',
      confirmText: 'Выбрать',
    );
    if (context.mounted && chosen != null) {
      controller.text = formatDate(orderDate(chosen));
    }
  }

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: controller,
    enabled: enabled,
    readOnly: true,
    showCursor: false,
    onTap: enabled ? () => _pickDate(context) : null,
    validator: (value) =>
        parseOrderDate(value) == null ? 'Выберите дату выполнения' : null,
    decoration: InputDecoration(
      labelText: 'Дата выполнения',
      suffixIcon: IconButton(
        tooltip: 'Открыть календарь',
        onPressed: enabled ? () => _pickDate(context) : null,
        icon: const Icon(Icons.calendar_today_outlined),
      ),
    ),
  );
}

String? contactPhone(String nationalNumber) =>
    nationalNumber.isEmpty ? null : '+7 $nationalNumber';

class ContactPhoneField extends StatelessWidget {
  const ContactPhoneField({
    super.key,
    required this.controller,
    required this.enabled,
  });

  final TextEditingController controller;
  final bool enabled;

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: controller,
    enabled: enabled,
    keyboardType: TextInputType.phone,
    inputFormatters: const [_NationalPhoneFormatter()],
    validator: (value) {
      final digits = (value ?? '').replaceAll(RegExp(r'[^0-9]'), '');
      return digits.isEmpty || digits.length == 10 ? null : 'Введите 10 цифр';
    },
    decoration: InputDecoration(
      labelText: 'Телефон',
      floatingLabelBehavior: FloatingLabelBehavior.always,
      hintText: '999 123-45-67',
      prefixIcon: Padding(
        padding: const EdgeInsets.only(left: 12, right: 9, top: 8, bottom: 8),
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(
              right: BorderSide(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
          ),
          child: const Padding(
            padding: EdgeInsets.only(right: 9),
            child: Align(widthFactor: 1, heightFactor: 1, child: Text('+7')),
          ),
        ),
      ),
    ),
  );
}

class _NationalPhoneFormatter extends TextInputFormatter {
  const _NationalPhoneFormatter();

  static final _digit = RegExp(r'[0-9]');

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (!newValue.composing.isCollapsed) return newValue;
    final text = newValue.text;
    var digits = _digit.allMatches(text).map((match) => match[0]!).join();
    final hasCountryCode =
        text.trimLeft().startsWith('+7') ||
        (digits.length == 11 &&
            (digits.startsWith('7') || digits.startsWith('8')));
    if (hasCountryCode) digits = digits.substring(1);
    if (digits.length > 10) digits = digits.substring(0, 10);
    final formatted = StringBuffer();
    for (var index = 0; index < digits.length; index++) {
      if (index == 3) formatted.write(' ');
      if (index == 6 || index == 8) formatted.write('-');
      formatted.write(digits[index]);
    }
    final localText = formatted.toString();
    int caret(int offset) {
      if (offset < 0) return localText.length;
      final count =
          _digit.allMatches(text.substring(0, offset)).length -
          (hasCountryCode ? 1 : 0);
      return count <= 0
          ? 0
          : _digit.allMatches(localText).take(count).lastOrNull?.end ?? 0;
    }

    return TextEditingValue(
      text: localText,
      selection: TextSelection(
        baseOffset: caret(newValue.selection.baseOffset),
        extentOffset: caret(newValue.selection.extentOffset),
      ),
    );
  }
}

double? parsePrice(String? input) {
  final value = (input ?? '')
      .trim()
      .replaceAll(RegExp(r'\s'), '')
      .replaceAll(',', '.');
  if (!RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(value)) return null;
  final price = double.tryParse(value);
  return price != null && price.isFinite ? price : null;
}

String orderMoney(double value) => (value % 1 == 0)
    ? formatMoney(value)
    : '${value.toStringAsFixed(2).replaceAll('.', ',')} ₽';

String? requiredText(String? value) =>
    (value ?? '').trim().isEmpty ? 'Заполните поле' : null;

Widget pairedFields(Widget first, Widget second) => LayoutBuilder(
  builder: (context, constraints) => constraints.maxWidth < 360
      ? Column(children: [first, const SizedBox(height: 12), second])
      : Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: first),
            const SizedBox(width: 12),
            Expanded(child: second),
          ],
        ),
);
