import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/glyph.dart';
import 'package:prism_ui/icons/icons.dart' as icons;
import 'package:prism_ui/prism_ui.dart' as p;
import 'package:luci_mobile/ilink/ilink_glass.dart';
import 'package:luci_mobile/ilink/ilink_theme.dart';

/// Page shell with a scroll-aware floating Liquid Glass header, optional
/// pull-to-refresh gesture, automatic back button on pushed routes, and
/// `BottomInsetScope`-aware bottom padding.
class ILinkPage extends StatefulWidget {
  const ILinkPage({
    super.key,
    required this.title,
    required this.children,
    this.onRefresh,
    this.refreshing = false,
    this.scroll = true,
    this.action,
    this.leading,
    this.trailingAction,
  });

  final String title;
  final List<Widget> children;
  final VoidCallback? onRefresh;
  final bool refreshing;
  final bool scroll;

  /// Extra page-bar button, drawn before the refresh control.
  final Widget? action;

  /// Explicit leading widget; defaults to a Back button when `Navigator.canPop`.
  final Widget? leading;

  /// Optional extra widget after refresh (deprecated alias kept internal).
  final Widget? trailingAction;

  static const barHeight = 64.0;

  @override
  State<ILinkPage> createState() => _ILinkPageState();
}

class _ILinkPageState extends State<ILinkPage> {
  bool _collapsed = false;
  bool _armedPull = false;

  bool _onScroll(ScrollNotification notification) {
    if (notification.depth != 0) return false;
    final pixels = notification.metrics.pixels;
    final next = _collapsed ? pixels > 2 : pixels > 12;
    if (next != _collapsed) setState(() => _collapsed = next);

    if (widget.onRefresh != null && !widget.refreshing) {
      if (pixels < -72 && !_armedPull) {
        _armedPull = true;
        HapticFeedback.mediumImpact();
      } else if (notification is ScrollEndNotification && _armedPull) {
        _armedPull = false;
        widget.onRefresh!();
      } else if (pixels >= -8 && notification is ScrollEndNotification) {
        _armedPull = false;
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = p.Theme.of(context).colorScheme;
    final pageColor = p.SurfaceLevel.page.colorOf(scheme);
    final statusInset = MediaQuery.paddingOf(context).top;
    final dockInset = p.BottomInsetScope.of(context);
    final bottomPadding =
        (dockInset > 0 ? dockInset + 24 : 28) +
        MediaQuery.paddingOf(context).bottom;
    final dark = scheme.brightness == Brightness.dark;
    final canPop = Navigator.maybeOf(context)?.canPop() ?? false;
    final leading =
        widget.leading ??
        (canPop
            ? p.AppBarActionButton(
                data: p.IconButtonData(
                  glyph: ILinkGlyphs.arrowBack,
                  tooltip: '返回',
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
              )
            : null);

    final titleWidget = Text(
      widget.title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: (_collapsed ? p.AppTextStyle.title3 : p.AppTextStyle.pageTitle)
          .of(context, emphasized: _collapsed)
          .copyWith(letterSpacing: _collapsed ? -0.2 : -0.5),
    );

    final barRow = SizedBox(
      height: ILinkPage.barHeight,
      child: Row(
        children: [
          SizedBox(width: leading != null ? 8 : 20),
          if (leading != null) ...[leading, const SizedBox(width: 4)],
          Expanded(child: titleWidget),
          if (widget.action != null) ...[
            widget.action!,
            const SizedBox(width: 4),
          ],
          if (widget.onRefresh != null) ...[
            ILinkRefreshButton(
              refreshing: widget.refreshing,
              onPressed: widget.onRefresh,
            ),
            const SizedBox(width: 8),
          ] else
            const SizedBox(width: 12),
        ],
      ),
    );

    final header = _collapsed
        ? Container(
            padding: EdgeInsets.fromLTRB(14, statusInset + 4, 14, 6),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  pageColor.withValues(alpha: 0.92),
                  pageColor.withValues(alpha: 0.0),
                ],
              ),
            ),
            child: ILinkGlassSurface(
              radius: 26,
              blur: 20,
              shadows: [
                BoxShadow(
                  color: scheme.shadow.withValues(alpha: dark ? 0.35 : 0.08),
                  blurRadius: 20,
                  offset: const Offset(0, 6),
                ),
              ],
              child: barRow,
            ),
          )
        : Container(
            padding: EdgeInsets.only(top: statusInset),
            color: pageColor.withValues(alpha: 0.0),
            child: barRow,
          );

    final headerHeight = statusInset + ILinkPage.barHeight + 4;
    final scrollPhysics = widget.onRefresh != null
        ? const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics())
        : const AlwaysScrollableScrollPhysics();

    final body = ILinkAmbientBackground(
      child: Stack(
        fit: StackFit.expand,
        children: [
          NotificationListener<ScrollNotification>(
            onNotification: _onScroll,
            child: widget.scroll
                ? ListView(
                    physics: scrollPhysics,
                    padding: EdgeInsets.fromLTRB(18, 0, 18, bottomPadding),
                    children: [
                      SizedBox(height: headerHeight + 4),
                      ...widget.children,
                    ],
                  )
                : Padding(
                    padding: EdgeInsets.fromLTRB(
                      18,
                      headerHeight,
                      18,
                      bottomPadding,
                    ),
                    child: Column(children: widget.children),
                  ),
          ),
          Align(
            alignment: Alignment.topCenter,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              child: KeyedSubtree(key: ValueKey(_collapsed), child: header),
            ),
          ),
        ],
      ),
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: const Color(0x00000000),
        statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
        statusBarBrightness: dark ? Brightness.dark : Brightness.light,
        systemNavigationBarColor: pageColor,
      ),
      child: p.PrismScaffold(
        bar: const _NoBar(),
        backgroundColor: pageColor,
        body: body,
      ),
    );
  }
}

class _NoBar extends StatelessWidget implements PreferredSizeWidget {
  const _NoBar();

  @override
  Size get preferredSize => Size.zero;

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

class ILinkCard extends StatelessWidget {
  const ILinkCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.color,
    this.onTap,
    this.radius = 24,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;
  final VoidCallback? onTap;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final scheme = p.Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final borderSide = BorderSide(
      color: dark
          ? const Color(0xFFFFFFFF).withValues(alpha: 0.08)
          : const Color(0xFFFFFFFF).withValues(alpha: 0.75),
      width: 0.8,
    );
    final box = Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: padding,
      decoration: ShapeDecoration(
        color: color ?? p.SurfaceLevel.card.colorOf(scheme),
        shape: p.AppShape.all(radius).copyWith(side: borderSide),
        shadows: [
          BoxShadow(
            color: scheme.shadow.withValues(alpha: dark ? 0.28 : 0.06),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: child,
    );
    if (onTap == null) return box;
    return ILinkSpringPress(onTap: onTap, child: box);
  }
}

/// Flat hairline divider for rows inside an [ILinkCard] or [ILinkExpandableCard].
class ILinkDivider extends StatelessWidget {
  const ILinkDivider({super.key, this.indent = 0});

  final double indent;

  @override
  Widget build(BuildContext context) {
    final color = p.Theme.of(
      context,
    ).colorScheme.outlineVariant.withValues(alpha: 0.35);
    return Container(
      height: 0.7,
      margin: EdgeInsets.only(left: indent, top: 8, bottom: 8),
      color: color,
    );
  }
}

/// A flat surface row inside an existing card (avoids nested drop shadows).
class ILinkInsetRow extends StatelessWidget {
  const ILinkInsetRow({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final scheme = p.Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final box = Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: padding,
      decoration: ShapeDecoration(
        color: scheme.surfaceContainerHighest.withValues(
          alpha: dark ? 0.38 : 0.55,
        ),
        shape: p.AppShape.all(16),
      ),
      child: child,
    );
    if (onTap == null) return box;
    return ILinkSpringPress(onTap: onTap, child: box);
  }
}

/// A card whose body collapses behind its header row.
class ILinkExpandableCard extends StatelessWidget {
  const ILinkExpandableCard({
    super.key,
    required this.title,
    required this.summary,
    required this.expanded,
    required this.onToggle,
    required this.child,
  });

  final String title;
  final String summary;
  final bool expanded;
  final VoidCallback onToggle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = p.Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: ShapeDecoration(
        color: p.SurfaceLevel.card.colorOf(scheme),
        shape: p.AppShape.all(24).copyWith(
          side: BorderSide(
            color: dark
                ? const Color(0xFFFFFFFF).withValues(alpha: 0.08)
                : const Color(0xFFFFFFFF).withValues(alpha: 0.75),
            width: 0.8,
          ),
        ),
        shadows: [
          BoxShadow(
            color: scheme.shadow.withValues(alpha: dark ? 0.28 : 0.06),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          p.PressSurface(
            fill: const Color(0x00000000),
            shape: p.AppShape.all(24),
            onPressed: onToggle,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 14, 16),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: p.AppTextStyle.headline.of(context)),
                        const SizedBox(height: 4),
                        Text(
                          summary,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: p.AppTextStyle.caption1
                              .of(context)
                              .copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  AnimatedRotation(
                    turns: expanded ? 0.5 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: icons.GlyphIcon(
                      ILinkGlyphs.chevronDown,
                      size: 20,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: expanded
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: child,
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }
}

class ILinkSectionTitle extends StatelessWidget {
  const ILinkSectionTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(6, 12, 6, 8),
    child: Text(
      text,
      style: p.AppTextStyle.footnote
          .of(context, emphasized: true)
          .copyWith(color: p.Theme.of(context).colorScheme.onSurfaceVariant),
    ),
  );
}

class ILinkMetric extends StatelessWidget {
  const ILinkMetric({
    super.key,
    required this.label,
    required this.value,
    this.detail,
    this.progress,
  });

  final String label;
  final String value;
  final String? detail;
  final double? progress;

  @override
  Widget build(BuildContext context) {
    final scheme = p.Theme.of(context).colorScheme;
    return ILinkCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: p.AppTextStyle.caption1
                .of(context)
                .copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 8),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              value,
              style: p.AppTextStyle.title2
                  .of(context, emphasized: true)
                  .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
            ),
          ),
          if (progress != null) ...[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: SizedBox(
                height: 4,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: scheme.outlineVariant.withValues(alpha: 0.25),
                      ),
                    ),
                    FractionallySizedBox(
                      alignment: AlignmentDirectional.centerStart,
                      widthFactor: progress!.clamp(0.0, 1.0),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: progress! > 0.85
                              ? scheme.error
                              : scheme.primary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          if (detail != null) ...[
            const SizedBox(height: 6),
            Text(
              detail!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: p.AppTextStyle.caption2
                  .of(context)
                  .copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }
}

class ILinkKeyValue extends StatelessWidget {
  const ILinkKeyValue(
    this.label,
    this.value, {
    super.key,
    this.copyable = false,
    this.tabular = false,
  });

  final String label;
  final String value;
  final bool copyable;
  final bool tabular;

  @override
  Widget build(BuildContext context) {
    final scheme = p.Theme.of(context).colorScheme;
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 72, maxWidth: 112),
            child: Text(
              label,
              style: p.AppTextStyle.footnote
                  .of(context)
                  .copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: p.AppTextStyle.footnote
                  .of(context)
                  .copyWith(
                    fontFeatures: tabular
                        ? const [FontFeature.tabularFigures()]
                        : null,
                  ),
            ),
          ),
          if (copyable && value.isNotEmpty && value != '—') ...[
            const SizedBox(width: 6),
            icons.GlyphIcon(
              ILinkGlyphs.copy,
              size: 13,
              color: scheme.onSurfaceVariant,
            ),
          ],
        ],
      ),
    );
    if (!copyable || value.isEmpty || value == '—') return row;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        Clipboard.setData(ClipboardData(text: value));
        HapticFeedback.selectionClick();
        showILinkToast(context, '已复制 $label', isSuccess: true);
      },
      child: row,
    );
  }
}

class ILinkStatusPill extends StatelessWidget {
  const ILinkStatusPill(
    this.text, {
    super.key,
    this.online = true,
    this.accent,
  });

  final String text;
  final bool online;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final scheme = p.Theme.of(context).colorScheme;
    final color = accent ?? (online ? scheme.success : scheme.error);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: ShapeDecoration(
        color: color.withValues(alpha: 0.13),
        shape: p.AppShape.full.copyWith(
          side: BorderSide(color: color.withValues(alpha: 0.25), width: 0.6),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6.5,
            height: 6.5,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            text,
            style: p.AppTextStyle.caption1
                .of(context, emphasized: true)
                .copyWith(color: color),
          ),
        ],
      ),
    );
  }
}

class ILinkMessage extends StatelessWidget {
  const ILinkMessage(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = p.Theme.of(context).colorScheme;
    return ILinkCard(
      color: scheme.errorContainer.withValues(alpha: 0.55),
      child: Row(
        children: [
          icons.GlyphIcon(
            ILinkGlyphs.warning,
            size: 18,
            color: scheme.onErrorContainer,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: p.AppTextStyle.footnote
                  .of(context)
                  .copyWith(color: scheme.onErrorContainer),
            ),
          ),
        ],
      ),
    );
  }
}

class ILinkLoading extends StatelessWidget {
  const ILinkLoading({super.key, this.label = '正在连接 iStoreOS'});

  final String label;

  @override
  Widget build(BuildContext context) => p.Surface(
    color: p.SurfaceLevel.page.colorOf(p.Theme.of(context).colorScheme),
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const p.ActivityIndicator(size: 28),
          const SizedBox(height: 18),
          Text(label, style: p.AppTextStyle.subheadline.of(context)),
        ],
      ),
    ),
  );
}

class ILinkRefreshButton extends StatelessWidget {
  const ILinkRefreshButton({
    super.key,
    required this.onPressed,
    this.refreshing = false,
  });

  final VoidCallback? onPressed;
  final bool refreshing;

  @override
  Widget build(BuildContext context) {
    final scheme = p.Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final enabled = !refreshing && onPressed != null;
    final fillColor = scheme.surfaceContainerHighest.withValues(
      alpha: dark ? 0.58 : 0.78,
    );
    final rimColor = const Color(
      0xFFFFFFFF,
    ).withValues(alpha: dark ? 0.10 : 0.72);
    final iconColor = enabled
        ? scheme.onSurface
        : scheme.onSurface.withValues(alpha: 0.38);

    return Semantics(
      button: true,
      enabled: enabled,
      label: '刷新',
      child: ILinkSpringPress(
        onTap: enabled ? onPressed : null,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Center(
            child: Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: fillColor,
                border: Border.all(color: rimColor, width: 0.8),
              ),
              child: Center(
                child: refreshing
                    ? const p.ActivityIndicator(size: 18)
                    : CustomPaint(
                        size: const Size.square(20),
                        painter: _RefreshIconPainter(iconColor),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RefreshIconPainter extends CustomPainter {
  const _RefreshIconPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const startAngle = 0.62;
    const sweepAngle = 5.16;
    const endAngle = startAngle + sweepAngle - 2 * math.pi;

    final side = size.shortestSide;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = side * 0.31;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.1
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      startAngle,
      sweepAngle,
      false,
      paint,
    );

    final tip = Offset(
      center.dx + radius * math.cos(endAngle),
      center.dy + radius * math.sin(endAngle),
    );
    final barb = radius * 0.56;
    final arrow = Path()
      ..moveTo(tip.dx, tip.dy - barb)
      ..lineTo(tip.dx, tip.dy)
      ..lineTo(tip.dx - barb, tip.dy);
    canvas.drawPath(arrow, paint);
  }

  @override
  bool shouldRepaint(_RefreshIconPainter oldDelegate) =>
      oldDelegate.color != color;
}

class ILinkEmpty extends StatelessWidget {
  const ILinkEmpty(this.text, {super.key, this.glyph = ILinkGlyphs.files});

  final String text;
  final Glyph glyph;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 42),
    child: Center(
      child: Column(
        children: [
          icons.GlyphIcon(
            glyph,
            size: 36,
            color: p.Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 12),
          Text(
            text,
            style: p.AppTextStyle.subheadline
                .of(context)
                .copyWith(
                  color: p.Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
        ],
      ),
    ),
  );
}
