import 'package:flutter/material.dart';

import '../app/nav.dart';
import '../app/shell.dart';
import '../widgets/cm_widgets.dart';

/// Zatím prázdná stránka – v dalších fázích ji nahradí skutečný obsah.
class StubPage extends StatelessWidget {
  const StubPage({super.key, required this.item});
  final NavItem item;

  @override
  Widget build(BuildContext context) => CmPage(children: [
        CmPageHead(title: item.label, subtitle: 'Připravujeme'),
        const CmEmpty('Tahle stránka přijde v další fázi.'),
      ]);
}
