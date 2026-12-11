import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/glyph.dart';
import 'package:prism_ui/icons/glyphs.dart' as pg;
import 'package:prism_ui/prism_ui.dart' as p;

/// Shared Prism theme. prism_ui is pinned to FlClash's submodule commit.
abstract final class ILinkTheme {
  static const seed = Color(0xFF5E5CE6);

  static p.ThemeData of(Brightness brightness) {
    final scheme = p.ColorScheme.fromSeed(
      seedColor: seed,
      brightness: brightness,
      style: p.ColorStyle.vivid,
    );
    return p.ThemeData(
      colorScheme: scheme,
      fontFamilyFallback: const [
        'Noto Sans CJK SC',
        'Source Han Sans SC',
        'Microsoft YaHei',
        'sans-serif',
      ],
      elevatedColorScheme: brightness == Brightness.dark
          ? scheme.elevated
          : null,
    );
  }
}

/// Unified vector glyph set (Prism + domain icons; zero raw Unicode hacks).
abstract final class ILinkGlyphs {
  static const arrowBack = pg.Glyphs.arrowBack;
  static const chevronForward = pg.Glyphs.chevronForward;
  static const search = pg.Glyphs.search;
  static const copy = pg.Glyphs.copy;
  static const check = pg.Glyphs.check;
  static const close = pg.Glyphs.close;
  static const sort = pg.Glyphs.sort;
  static const more = pg.Glyphs.more;

  static const proxy = Glyph([
    GlyphCircle(12, 12, 8.8),
    GlyphOval(8.2, 3.2, 15.8, 20.8, role: GlyphRole.detail),
    GlyphPolyline([
      GlyphVertex(3.2, 12),
      GlyphVertex(20.8, 12),
    ], role: GlyphRole.detail),
  ]);

  static const network = proxy;

  static const files = Glyph([
    GlyphPolyline([
      GlyphVertex(3.5, 6.5, 2.5),
      GlyphVertex(10, 6.5),
      GlyphVertex(13, 3.5),
      GlyphVertex(20.5, 3.5, 2.5),
      GlyphVertex(20.5, 20.5, 2.5),
      GlyphVertex(3.5, 20.5, 2.5),
    ], closed: true),
  ]);

  static const folder = files;

  static const file = Glyph([
    GlyphPolyline([
      GlyphVertex(5.5, 3, 2),
      GlyphVertex(14, 3),
      GlyphVertex(18.5, 7.5),
      GlyphVertex(18.5, 21, 2),
      GlyphVertex(5.5, 21, 2),
    ], closed: true),
    GlyphPolyline([
      GlyphVertex(13.5, 3.2),
      GlyphVertex(13.5, 8),
      GlyphVertex(18.3, 8),
    ], role: GlyphRole.detail),
  ]);

  static const video = Glyph([
    GlyphBox(3.5, 5.5, 20.5, 18.5, 3),
    GlyphPolyline([
      GlyphVertex(10, 9),
      GlyphVertex(16, 12),
      GlyphVertex(10, 15),
    ], closed: true),
  ]);

  static const audio = Glyph([
    GlyphCircle(8, 17, 2.8),
    GlyphCircle(16.5, 15.5, 2.8),
    GlyphPolyline([
      GlyphVertex(10.8, 17),
      GlyphVertex(10.8, 6),
      GlyphVertex(19.3, 4.5),
      GlyphVertex(19.3, 15.5),
    ], role: GlyphRole.line),
  ]);

  static const image = Glyph([
    GlyphBox(3.5, 4.5, 20.5, 19.5, 3),
    GlyphCircle(8.5, 9.5, 1.5, role: GlyphRole.detail, solid: true),
    GlyphPolyline([
      GlyphVertex(4.5, 17.5),
      GlyphVertex(9.5, 12.5),
      GlyphVertex(13.5, 16),
      GlyphVertex(16, 13.5),
      GlyphVertex(19.5, 17.5),
    ], role: GlyphRole.detail),
  ]);

  static const download = Glyph([
    GlyphPolyline([
      GlyphVertex(12, 4),
      GlyphVertex(12, 15.5),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(7.5, 11.5),
      GlyphVertex(12, 16, 0.4),
      GlyphVertex(16.5, 11.5),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(4.5, 19.5),
      GlyphVertex(19.5, 19.5),
    ], role: GlyphRole.line),
  ]);

  static const upload = Glyph([
    GlyphPolyline([
      GlyphVertex(12, 16),
      GlyphVertex(12, 4.5),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(7.5, 8.5),
      GlyphVertex(12, 4, 0.4),
      GlyphVertex(16.5, 8.5),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(4.5, 19.5),
      GlyphVertex(19.5, 19.5),
    ], role: GlyphRole.line),
  ]);

  static const terminal = Glyph([
    GlyphBox(3.5, 4.5, 20.5, 19.5, 3),
    GlyphPolyline([
      GlyphVertex(7.5, 9.5),
      GlyphVertex(11, 12.5),
      GlyphVertex(7.5, 15.5),
    ], role: GlyphRole.detail),
    GlyphPolyline([
      GlyphVertex(13, 15.5),
      GlyphVertex(16.5, 15.5),
    ], role: GlyphRole.detail),
  ]);

  static const bolt = Glyph([
    GlyphPolyline([
      GlyphVertex(13, 3),
      GlyphVertex(5.5, 13.5),
      GlyphVertex(11.5, 13.5),
      GlyphVertex(10.5, 21),
      GlyphVertex(18.5, 10.5),
      GlyphVertex(12.5, 10.5),
    ], closed: true),
  ]);

  static const shield = Glyph([
    GlyphPolyline([
      GlyphVertex(12, 3),
      GlyphVertex(19.5, 6),
      GlyphVertex(19.5, 12),
      GlyphVertex(12, 21),
      GlyphVertex(4.5, 12),
      GlyphVertex(4.5, 6),
    ], closed: true),
  ]);

  static const trash = Glyph([
    GlyphPolyline([
      GlyphVertex(4.5, 6.5),
      GlyphVertex(19.5, 6.5),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(9.5, 6.5),
      GlyphVertex(9.5, 4),
      GlyphVertex(14.5, 4),
      GlyphVertex(14.5, 6.5),
    ], role: GlyphRole.line),
    GlyphBox(6.5, 6.5, 17.5, 20, 2),
  ]);

  static const warning = Glyph([
    GlyphPolyline([
      GlyphVertex(12, 3.8, 1.2),
      GlyphVertex(20.5, 19.2, 1.2),
      GlyphVertex(3.5, 19.2, 1.2),
    ], closed: true),
    GlyphPolyline([
      GlyphVertex(12, 9.5),
      GlyphVertex(12, 14),
    ], role: GlyphRole.detail),
    GlyphCircle(12, 16.8, 0.9, role: GlyphRole.detail, solid: true),
  ]);

  static const play = Glyph([
    GlyphPolyline([
      GlyphVertex(7.5, 5.5, 0.8),
      GlyphVertex(18.5, 12, 0.8),
      GlyphVertex(7.5, 18.5, 0.8),
    ], closed: true),
  ]);

  static const plus = Glyph([
    GlyphPolyline([
      GlyphVertex(12, 5),
      GlyphVertex(12, 19),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(5, 12),
      GlyphVertex(19, 12),
    ], role: GlyphRole.line),
  ]);

  static const dashboard = Glyph([
    GlyphBox(3.5, 3.5, 10.5, 11.5, 2),
    GlyphBox(13.5, 3.5, 20.5, 9.5, 2),
    GlyphBox(3.5, 14.5, 10.5, 20.5, 2),
    GlyphBox(13.5, 12.5, 20.5, 20.5, 2),
  ]);

  static const clients = Glyph([
    GlyphCircle(12, 5.2, 2.4),
    GlyphCircle(5.2, 17.6, 2.4),
    GlyphCircle(18.8, 17.6, 2.4),
    GlyphLink(Offset(12, 5.2), Offset(5.2, 17.6), 2.4),
    GlyphLink(Offset(12, 5.2), Offset(18.8, 17.6), 2.4),
    GlyphLink(Offset(5.2, 17.6), Offset(18.8, 17.6), 2.4),
  ]);

  static const tools = Glyph([
    GlyphBox(3, 7, 21, 20, 2.8),
    GlyphPolyline([
      GlyphVertex(9, 7),
      GlyphVertex(9, 4.6, 1.4),
      GlyphVertex(15, 4.6, 1.4),
      GlyphVertex(15, 7),
    ]),
    GlyphPolyline([
      GlyphVertex(3.2, 12.6),
      GlyphVertex(9.6, 12.6),
    ], role: GlyphRole.detail),
    GlyphPolyline([
      GlyphVertex(14.4, 12.6),
      GlyphVertex(20.8, 12.6),
    ], role: GlyphRole.detail),
    GlyphBox(10.4, 11, 13.6, 14.4, 1, role: GlyphRole.detail),
  ]);

  static const settings = Glyph([
    GlyphCircle(12, 12, 4.2, role: GlyphRole.detail),
    GlyphCircle(12, 12, 8.2),
    GlyphPolyline([
      GlyphVertex(12, 1.8),
      GlyphVertex(12, 4.4),
    ], role: GlyphRole.detail),
    GlyphPolyline([
      GlyphVertex(12, 19.6),
      GlyphVertex(12, 22.2),
    ], role: GlyphRole.detail),
    GlyphPolyline([
      GlyphVertex(1.8, 12),
      GlyphVertex(4.4, 12),
    ], role: GlyphRole.detail),
    GlyphPolyline([
      GlyphVertex(19.6, 12),
      GlyphVertex(22.2, 12),
    ], role: GlyphRole.detail),
  ]);

  static const chevronDown = Glyph([
    GlyphPolyline([
      GlyphVertex(5.5, 9.5),
      GlyphVertex(12, 16, 0.4),
      GlyphVertex(18.5, 9.5),
    ], role: GlyphRole.line),
  ]);

  static const refresh = Glyph([
    GlyphArc(12, 12, 7.4, 0.62, 5.16, role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(18.48, 4.35),
      GlyphVertex(18.48, 8.43, 0.3),
      GlyphVertex(14.40, 8.43),
    ], role: GlyphRole.line),
  ]);
}
