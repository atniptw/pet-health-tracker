import 'package:flutter/material.dart';

import '../../domain/pet.dart';
import '../common/value_choices.dart';

/// One choice per [Species], with [selected] picked.
class SpeciesChoices extends StatelessWidget {
  const SpeciesChoices({super.key, required this.selected, required this.onSelected});

  final Species selected;
  final ValueChanged<Species> onSelected;

  @override
  Widget build(BuildContext context) => ValueChoices(
    values: Species.values,
    label: (species) => species.label,
    picked: selected,
    onPicked: onSelected,
  );
}
