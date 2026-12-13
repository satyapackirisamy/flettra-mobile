import 'package:flutter/material.dart';

import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../widgets/garage/garage_source.dart';
import '../widgets/garage/garage_tab.dart';

/// The rider's own Garage as a page of its own, opened from the side menu.
/// The same list the You page shows as a tab, under a plain app bar.
class GarageScreen extends StatefulWidget {
  const GarageScreen({super.key, this.source});

  /// Where the vehicles come from. Null is the signed-in rider's own garage;
  /// a test passes its own.
  final GarageSource? source;

  @override
  State<GarageScreen> createState() => _GarageScreenState();
}

class _GarageScreenState extends State<GarageScreen> {
  late final GarageSource _source = widget.source ?? GarageSource.mine();

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Scaffold(
      backgroundColor: c.surface,
      appBar: AppBar(
        backgroundColor: c.surface,
        title: Text('Garage', style: AppTypography.title.copyWith(color: c.ink)),
      ),
      body: GarageTab(source: _source, inNestedScroll: false),
    );
  }
}
