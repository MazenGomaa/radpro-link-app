import 'package:flutter/material.dart';

import '../model/models.dart';

/// [preferred] (the Settings default) is listed first.
Future<DoseUnit?> pickDoseUnit(
  BuildContext context,
  String title, {
  DoseUnit? preferred,
}) => showDialog<DoseUnit>(
  context: context,
  builder: (ctx) => SimpleDialog(
    title: Text(title),
    children: [
      for (final u in [
        ?preferred,
        ...DoseUnit.values.where((u) => u != preferred),
      ])
        SimpleDialogOption(
          onPressed: () => Navigator.of(ctx).pop(u),
          child: Text(u == DoseUnit.cpm ? 'cpm only' : u.label),
        ),
    ],
  ),
);
