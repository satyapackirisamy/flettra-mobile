import 'package:flutter/material.dart';

import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../widgets/garage/garage_source.dart';
import '../widgets/garage/garage_tab.dart';
import '../widgets/garage/papers_source.dart';
import '../services/usage_data.dart';

/// The rider's own Garage as a page of its own, opened from the side menu
/// and from a paper reminder. The same list the You page shows as a tab,
/// under a plain app bar, and below it the rider's papers.
class GarageScreen extends StatefulWidget {
  const GarageScreen({super.key, this.source, this.papers});

  /// Where the vehicles come from. Null is the signed-in rider's own garage;
  /// a test passes its own.
  final GarageSource? source;

  /// Where the papers come from. Null is the signed-in rider's own, unless
  /// a test passed its own [source]: then there are none unless it says so.
  final PapersSource? papers;

  @override
  State<GarageScreen> createState() => _GarageScreenState();
}

class _GarageScreenState extends State<GarageScreen> {
  @override
  void initState() {
    super.initState();
    UsageData.instance.screen(UsageScreen.garage);
  }

  late final GarageSource _source = widget.source ?? GarageSource.mine();
  late final PapersSource? _papers =
      widget.papers ?? (widget.source == null ? PapersSource.mine() : null);

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Scaffold(
      backgroundColor: c.surface,
      appBar: AppBar(
        backgroundColor: c.surface,
        title: Text('Garage', style: AppTypography.title.copyWith(color: c.ink)),
      ),
      body: GarageTab(source: _source, papers: _papers, inNestedScroll: false),
    );
  }
}
