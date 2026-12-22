import 'package:flutter/material.dart';

import '../../domain/names.dart';
import 'code_unit_limit.dart';

/// The name of a pet or a person, up to [maxNameLength] characters and
/// [maxNameCodeUnits] UTF-16 code units.
class NameField extends StatelessWidget {
  const NameField({super.key, required this.controller});

  final TextEditingController controller;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    maxLength: maxNameLength,
    inputFormatters: const [CodeUnitLimit(maxNameCodeUnits)],
    textCapitalization: TextCapitalization.words,
    decoration: const InputDecoration(labelText: 'Name'),
  );
}

/// Submits the name in [name]: enabled while it isn't blank and no save is
/// in flight ([saving]).
class NameSubmitButton extends StatelessWidget {
  const NameSubmitButton({
    super.key,
    required this.name,
    required this.saving,
    required this.label,
    required this.onPressed,
  });

  final TextEditingController name;
  final bool saving;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: name,
    builder: (context, _) => FilledButton(
      onPressed: name.text.trim().isEmpty || saving ? null : onPressed,
      child: Text(label),
    ),
  );
}
