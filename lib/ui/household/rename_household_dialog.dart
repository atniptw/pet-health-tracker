import 'package:flutter/material.dart';

import '../../data/report_failure.dart';
import '../../domain/household.dart';
import '../app_scope.dart';
import '../common/name_field.dart';

/// Asks for a new name for [household] and saves it, closing once the server
/// has it. A failed save is reported and leaves the dialog open.
class RenameHouseholdDialog extends StatefulWidget {
  const RenameHouseholdDialog({super.key, required this.household});

  final Household household;

  static Future<void> show(BuildContext context, Household household) => showDialog<void>(
    context: context,
    builder: (_) => RenameHouseholdDialog(household: household),
  );

  @override
  State<RenameHouseholdDialog> createState() => _RenameHouseholdDialogState();
}

class _RenameHouseholdDialogState extends State<RenameHouseholdDialog> {
  late final _name = TextEditingController(text: widget.household.name);
  var _saving = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    var saved = false;
    try {
      await AppScope.of(context).households!.rename(widget.household.id, _name.text);
      saved = true;
    } on Object catch (_, stack) {
      reportFailure('Renaming the household', stack);
    }
    if (!mounted) return;
    if (!saved) return setState(() => _saving = false);
    if (ModalRoute.isCurrentOf(context) ?? false) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Rename'),
    content: NameField(controller: _name),
    actions: [
      TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
      NameSubmitButton(name: _name, saving: _saving, label: 'Save', onPressed: _save),
    ],
  );
}
