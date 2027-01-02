import 'package:flutter/material.dart';

/// Semantic colour tokens for Flettra, in both themes.
///
/// Material's [ColorScheme] covers primary/surface/error and little else, so
/// the tokens the app actually reasons about — "the route colour", "the wash
/// behind a success badge" — live here as a [ThemeExtension].
///
/// Read them with `context.c` (see [FlettraColorsX]) rather than importing
/// hex literals. The audit counted 675 hard-coded `Color(0x…)` values in widget
/// code; every one of them is a place the dark theme would have broken.
@immutable
class FlettraColors extends ThemeExtension<FlettraColors> {
  const FlettraColors({
    required this.brand,
    required this.brandWash,
    required this.onBrand,
    required this.highlight,
    required this.onHighlight,
    required this.route,
    required this.routeWash,
    required this.ink,
    required this.ink2,
    required this.ink3,
    required this.onInk,
    required this.surface,
    required this.surfaceSunken,
    required this.surfaceRaised,
    required this.rule,
    required this.ruleSoft,
    required this.ok,
    required this.okWash,
    required this.warn,
    required this.warnWash,
    required this.testMark,
    required this.bad,
    required this.badWash,
    required this.scrim,
    required this.strong,
    required this.onStrong,
    required this.solid,
    required this.onSolid,
    required this.photoChip,
    required this.onPhotoChip,
    required this.accentText,
  });

  /// The action colour. Filled buttons, active states, links.
  final Color brand;

  /// Tinted ground for brand-coloured badges and highlighted rows.
  final Color brandWash;

  /// Foreground on top of [brand].
  final Color onBrand;

  /// The logo's lime, as a fill. One emphatic thing per screen: the create
  /// button, the stub of a ticket, the mark under a headline word.
  ///
  /// Separate from [brand] because in the light theme [brand] has to be the
  /// deep olive — lime is unreadable as text or as a small label on white —
  /// while a lime *fill* with [onHighlight] on it reads well on both grounds.
  /// Never use it as a text colour.
  final Color highlight;

  /// Foreground on top of [highlight].
  final Color onHighlight;

  /// "Something is moving" — live tracking, map polylines, the departure
  /// timeline, shared location. Distinct from [brand], which means "act".
  final Color route;
  final Color routeWash;

  /// Primary text.
  final Color ink;

  /// Secondary text — supporting lines that are still meant to be read.
  final Color ink2;

  /// Tertiary text — metadata, placeholders, disabled glyphs.
  final Color ink3;

  /// Foreground on top of an [ink] fill — the selected filter chip, a "Full"
  /// badge, a "+11" bubble. Surface tokens are backgrounds and must not be
  /// borrowed for this, which is why it has its own name.
  final Color onInk;

  /// Default screen background.
  final Color surface;

  /// Recessed fill: grouped-list backgrounds, search fields, chip grounds.
  final Color surfaceSunken;

  /// Raised fill: cards, sheets, list groups.
  final Color surfaceRaised;

  /// Hairline separators between rows.
  final Color rule;

  /// A softer separator, for divisions inside a group.
  final Color ruleSoft;

  final Color ok;
  final Color okWash;
  final Color warn;
  final Color warnWash;

  /// The small "Test" word beside the name of a ride Flettra marked as a
  /// test ride. Brighter than [warn] so it is not missed, still readable as
  /// small text on the theme's surfaces.
  final Color testMark;
  final Color bad;
  final Color badWash;

  /// Overlay behind modals and sheets.
  final Color scrim;

  /// The fill of a card that is meant to be dark in both themes: the "Today"
  /// card on a ride, a points card, a rider's banner. Near black in Daylight,
  /// a lifted charcoal in Nightshift. Never use [ink] for this: [ink] is a
  /// text colour and turns cream in the dark theme. Carries [onStrong].
  final Color strong;

  /// Text and icons on [strong]. Light in both themes.
  final Color onStrong;

  /// The fill of a small solid control: the selected thumb of a segmented
  /// switch, a black pill button. Near black in Daylight, the lime in
  /// Nightshift. Carries [onSolid].
  final Color solid;

  /// Text and icons on [solid].
  final Color onSolid;

  /// A control or label sitting on a photograph: the back, share and more
  /// buttons on a cover, a date chip. The same near black in both themes,
  /// because the photograph under it does not change. Carries [onPhotoChip].
  final Color photoChip;

  /// Text and icons on [photoChip], and words written straight on a darkened
  /// photograph. White in both themes.
  final Color onPhotoChip;

  /// An accented word inside a line of text (the "next" in the Home
  /// headline). The ordinary text colour in Daylight, where a lime stroke is
  /// drawn behind it; the lime itself in Nightshift, where that stroke would
  /// hide a pale word.
  final Color accentText;

  // ── Light ────────────────────────────────────────────────────────────────

  static const FlettraColors light = FlettraColors(
    // Daylight — the default. Lime is unreadable as text on a light ground, so
    // here the brand resolves to the deep olive end of the same hue: legible
    // as a label and usable as a fill with white on top. The lime itself
    // survives as [highlight], a fill that always carries [onHighlight].
    brand: Color(0xFF43600A),
    brandWash: Color(0xFFEDF6D5),
    onBrand: Color(0xFFFFFFFF),
    highlight: Color(0xFFC5F12E),
    onHighlight: Color(0xFF11150D),
    route: Color(0xFF1A56B8),
    routeWash: Color(0xFFE6EEFB),
    ink: Color(0xFF12140F),
    ink2: Color(0xFF5C6156),
    ink3: Color(0xFF8D9385),
    onInk: Color(0xFFFFFFFF),
    surface: Color(0xFFFFFFFF),
    surfaceSunken: Color(0xFFF3F4EF),
    surfaceRaised: Color(0xFFFFFFFF),
    rule: Color(0xFFE2E4DA),
    ruleSoft: Color(0xFFEDEEE6),
    ok: Color(0xFF1B7F4B),
    okWash: Color(0xFFE4F3E9),
    warn: Color(0xFF8A5B0A),
    warnWash: Color(0xFFFBF1DC),
    testMark: Color(0xFFB45309),
    bad: Color(0xFFB3271A),
    badWash: Color(0xFFFCE9E7),
    scrim: Color(0x8C12140F),
    strong: Color(0xFF12140F),
    onStrong: Color(0xFFFFFFFF),
    solid: Color(0xFF12140F),
    onSolid: Color(0xFFFFFFFF),
    photoChip: Color(0xE612140F),
    onPhotoChip: Color(0xFFFFFFFF),
    accentText: Color(0xFF12140F),
  );

  // ── Dark ─────────────────────────────────────────────────────────────────

  static const FlettraColors dark = FlettraColors(
    // Nightshift. The lime is loud enough that it can only carry one thing per
    // screen — which is the point: the palette enforces the accent discipline
    // instead of relying on us to.
    brand: Color(0xFFB9F227),
    brandWash: Color(0xFF232D0C),
    onBrand: Color(0xFF0F1405),
    highlight: Color(0xFFB9F227),
    onHighlight: Color(0xFF0F1405),
    // Movement reads blue so it never competes with the lime for attention.
    route: Color(0xFF7FB2FF),
    routeWash: Color(0xFF121C2E),
    ink: Color(0xFFEDF2E6),
    ink2: Color(0xFF9AA692),
    ink3: Color(0xFF6B7565),
    onInk: Color(0xFF0B0D0A),
    surface: Color(0xFF161915),
    surfaceSunken: Color(0xFF0B0D0A),
    surfaceRaised: Color(0xFF161915),
    rule: Color(0xFF272B24),
    ruleSoft: Color(0xFF1F231C),
    ok: Color(0xFF5FD98A),
    okWash: Color(0xFF122A1C),
    warn: Color(0xFFE8B33D),
    warnWash: Color(0xFF2C2210),
    testMark: Color(0xFFFFC83D),
    bad: Color(0xFFFF7A6B),
    badWash: Color(0xFF2E1815),
    scrim: Color(0xB3000000),
    strong: Color(0xFF22271F),
    onStrong: Color(0xFFEDF2E6),
    solid: Color(0xFFB9F227),
    onSolid: Color(0xFF0F1405),
    photoChip: Color(0xE612140F),
    onPhotoChip: Color(0xFFFFFFFF),
    accentText: Color(0xFFB9F227),
  );

  @override
  FlettraColors copyWith({
    Color? brand,
    Color? brandWash,
    Color? onBrand,
    Color? highlight,
    Color? onHighlight,
    Color? route,
    Color? routeWash,
    Color? ink,
    Color? ink2,
    Color? ink3,
    Color? onInk,
    Color? surface,
    Color? surfaceSunken,
    Color? surfaceRaised,
    Color? rule,
    Color? ruleSoft,
    Color? ok,
    Color? okWash,
    Color? warn,
    Color? warnWash,
    Color? testMark,
    Color? bad,
    Color? badWash,
    Color? scrim,
    Color? strong,
    Color? onStrong,
    Color? solid,
    Color? onSolid,
    Color? photoChip,
    Color? onPhotoChip,
    Color? accentText,
  }) {
    return FlettraColors(
      brand: brand ?? this.brand,
      brandWash: brandWash ?? this.brandWash,
      onBrand: onBrand ?? this.onBrand,
      highlight: highlight ?? this.highlight,
      onHighlight: onHighlight ?? this.onHighlight,
      route: route ?? this.route,
      routeWash: routeWash ?? this.routeWash,
      ink: ink ?? this.ink,
      ink2: ink2 ?? this.ink2,
      ink3: ink3 ?? this.ink3,
      onInk: onInk ?? this.onInk,
      surface: surface ?? this.surface,
      surfaceSunken: surfaceSunken ?? this.surfaceSunken,
      surfaceRaised: surfaceRaised ?? this.surfaceRaised,
      rule: rule ?? this.rule,
      ruleSoft: ruleSoft ?? this.ruleSoft,
      ok: ok ?? this.ok,
      okWash: okWash ?? this.okWash,
      warn: warn ?? this.warn,
      warnWash: warnWash ?? this.warnWash,
      testMark: testMark ?? this.testMark,
      bad: bad ?? this.bad,
      badWash: badWash ?? this.badWash,
      scrim: scrim ?? this.scrim,
      strong: strong ?? this.strong,
      onStrong: onStrong ?? this.onStrong,
      solid: solid ?? this.solid,
      onSolid: onSolid ?? this.onSolid,
      photoChip: photoChip ?? this.photoChip,
      onPhotoChip: onPhotoChip ?? this.onPhotoChip,
      accentText: accentText ?? this.accentText,
    );
  }

  @override
  FlettraColors lerp(ThemeExtension<FlettraColors>? other, double t) {
    if (other is! FlettraColors) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return FlettraColors(
      brand: l(brand, other.brand),
      brandWash: l(brandWash, other.brandWash),
      onBrand: l(onBrand, other.onBrand),
      highlight: l(highlight, other.highlight),
      onHighlight: l(onHighlight, other.onHighlight),
      route: l(route, other.route),
      routeWash: l(routeWash, other.routeWash),
      ink: l(ink, other.ink),
      ink2: l(ink2, other.ink2),
      ink3: l(ink3, other.ink3),
      onInk: l(onInk, other.onInk),
      surface: l(surface, other.surface),
      surfaceSunken: l(surfaceSunken, other.surfaceSunken),
      surfaceRaised: l(surfaceRaised, other.surfaceRaised),
      rule: l(rule, other.rule),
      ruleSoft: l(ruleSoft, other.ruleSoft),
      ok: l(ok, other.ok),
      okWash: l(okWash, other.okWash),
      warn: l(warn, other.warn),
      warnWash: l(warnWash, other.warnWash),
      testMark: l(testMark, other.testMark),
      bad: l(bad, other.bad),
      badWash: l(badWash, other.badWash),
      scrim: l(scrim, other.scrim),
      strong: l(strong, other.strong),
      onStrong: l(onStrong, other.onStrong),
      solid: l(solid, other.solid),
      onSolid: l(onSolid, other.onSolid),
      photoChip: l(photoChip, other.photoChip),
      onPhotoChip: l(onPhotoChip, other.onPhotoChip),
      accentText: l(accentText, other.accentText),
    );
  }
}

/// `context.c.brand` — the way widget code should reach a colour.
extension FlettraColorsX on BuildContext {
  FlettraColors get c =>
      Theme.of(this).extension<FlettraColors>() ?? FlettraColors.light;
}
