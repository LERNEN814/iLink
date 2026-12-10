import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as p;

/// Manages the custom Impeller Liquid Glass SDF refraction shader lifecycle.
/// Falls back cleanly when running under Skia or widget tests.
abstract final class ILinkGlassShader {
  static ui.FragmentProgram? _program;
  static Future<void>? _loading;

  static bool get isReady => _program != null;

  static Future<void> ensureLoaded() {
    if (_program != null) return Future.value();
    return _loading ??= _load();
  }

  static Future<void> _load() async {
    try {
      _program = await ui.FragmentProgram.fromAsset(
        'shaders/liquid_glass.frag',
      );
    } catch (_) {
      // Widget tests or software rasterizers may not support runtime shaders.
      _program = null;
    }
  }

  static ui.FragmentShader? create({
    required Size size,
    required double radius,
    required Color tint,
    required bool dark,
    double refraction = 11.0,
    double dispersion = 1.6,
  }) {
    final program = _program;
    if (program == null) return null;
    final shader = program.fragmentShader();
    shader.setFloat(0, size.width.clamp(1.0, 8192.0));
    shader.setFloat(1, size.height.clamp(1.0, 8192.0));
    shader.setFloat(2, radius);
    shader.setFloat(3, refraction);
    shader.setFloat(4, dispersion);
    shader.setFloat(5, tint.r);
    shader.setFloat(6, tint.g);
    shader.setFloat(7, tint.b);
    shader.setFloat(8, tint.a);
    shader.setFloat(9, dark ? 1.0 : 0.0);
    return shader;
  }
}

/// Interactive refractive Liquid Glass surface with Impeller SDF shader + blur,
/// automatic Skia/test fallback, and crisp solid-surface fallback when glass is off.
class ILinkGlassSurface extends StatelessWidget {
  const ILinkGlassSurface({
    super.key,
    required this.child,
    this.radius = 24,
    this.padding,
    this.tint,
    this.blur = 16,
    this.refraction = 11,
    this.dispersion = 1.6,
    this.shadows,
  });

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry? padding;
  final Color? tint;
  final double blur;
  final double refraction;
  final double dispersion;
  final List<BoxShadow>? shadows;

  @override
  Widget build(BuildContext context) {
    final scheme = p.Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final glassOn = p.LiquidGlassScope.of(context);
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final shape = p.AppShape.all(radius);
    final resolvedTint =
        tint ??
        (dark
            ? scheme.surfaceContainerHigh.withValues(alpha: 0.56)
            : scheme.surfaceContainerLowest.withValues(alpha: 0.72));
    final borderColor = dark
        ? const Color(0xFFFFFFFF).withValues(alpha: 0.14)
        : const Color(0xFFFFFFFF).withValues(alpha: 0.65);

    final content = padding != null
        ? Padding(padding: padding!, child: child)
        : child;

    if (!glassOn) {
      return DecoratedBox(
        decoration: ShapeDecoration(
          color: tint ?? p.SurfaceLevel.card.colorOf(scheme),
          shape: shape,
          shadows: shadows,
        ),
        child: content,
      );
    }

    final useShader =
        ui.ImageFilter.isShaderFilterSupported &&
        ILinkGlassShader.isReady &&
        !reducedMotion;

    return DecoratedBox(
      decoration: ShapeDecoration(shape: shape, shadows: shadows),
      child: ClipPath(
        clipper: ShapeBorderClipper(shape: shape),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width =
                constraints.hasBoundedWidth && constraints.maxWidth > 0
                ? constraints.maxWidth
                : 320.0;
            final height =
                constraints.hasBoundedHeight && constraints.maxHeight > 0
                ? constraints.maxHeight
                : 64.0;
            final shader = useShader
                ? ILinkGlassShader.create(
                    size: Size(width, height),
                    radius: radius,
                    tint: resolvedTint,
                    dark: dark,
                    refraction: refraction,
                    dispersion: dispersion,
                  )
                : null;
            final blurFilter = ui.ImageFilter.blur(
              sigmaX: blur,
              sigmaY: blur,
              tileMode: TileMode.clamp,
            );
            final filter = shader != null
                ? ui.ImageFilter.compose(
                    outer: ui.ImageFilter.shader(shader),
                    inner: blurFilter,
                  )
                : blurFilter;
            return BackdropFilter(
              filter: filter,
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  color: shader != null
                      ? const Color(0x00000000)
                      : resolvedTint,
                  shape: p.AppShape.all(
                    radius,
                  ).copyWith(side: BorderSide(color: borderColor, width: 0.8)),
                ),
                child: content,
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Subtle multi-radial ambient backdrop tint so refractive Liquid Glass chrome
/// bends luminous color gradients instead of flat monochrome.
class ILinkAmbientBackground extends StatelessWidget {
  const ILinkAmbientBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = p.Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final base = p.SurfaceLevel.page.colorOf(scheme);
    final primaryGlow = scheme.primary.withValues(alpha: dark ? 0.11 : 0.07);
    final tertiaryGlow = scheme.tertiary.withValues(alpha: dark ? 0.08 : 0.05);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: base,
        gradient: RadialGradient(
          center: const Alignment(-0.85, -0.9),
          radius: 1.35,
          colors: [primaryGlow, base.withValues(alpha: 0)],
        ),
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(0.9, 0.75),
            radius: 1.2,
            colors: [tertiaryGlow, const Color(0x00000000)],
          ),
        ),
        child: child,
      ),
    );
  }
}

/// Critically damped tactile press surface inspired by Apple Fluid Interfaces:
/// reacts immediately on pointer-down and settles on a physical spring.
class ILinkSpringPress extends StatefulWidget {
  const ILinkSpringPress({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.haptic = true,
    this.scaleDown = 0.97,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool haptic;
  final double scaleDown;

  @override
  State<ILinkSpringPress> createState() => _ILinkSpringPressState();
}

class _ILinkSpringPressState extends State<ILinkSpringPress>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  static final _spring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 420,
    ratio: 1.0,
  );

  @override
  void initState() {
    super.initState();
    _controller = AnimationController.unbounded(vsync: this, value: 1.0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _animateTo(double target) {
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = target;
      return;
    }
    unawaited(
      _controller.animateWith(
        SpringSimulation(_spring, _controller.value, target, 0),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null || widget.onLongPress != null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: enabled ? (_) => _animateTo(widget.scaleDown) : null,
      onTapUp: enabled
          ? (_) {
              _animateTo(1.0);
              if (widget.haptic) unawaited(HapticFeedback.selectionClick());
            }
          : null,
      onTapCancel: enabled ? () => _animateTo(1.0) : null,
      onTap: widget.onTap,
      onLongPress: widget.onLongPress == null
          ? null
          : () {
              _animateTo(1.0);
              if (widget.haptic) unawaited(HapticFeedback.mediumImpact());
              widget.onLongPress?.call();
            },
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) => Transform.scale(
          scale: _controller.value.clamp(0.9, 1.03),
          child: child,
        ),
        child: widget.child,
      ),
    );
  }
}

/// Non-blocking Liquid Glass toast / HUD banner using Prism's BannerHost when
/// mounted, with a safe Overlay fallback.
void showILinkToast(
  BuildContext context,
  String message, {
  bool isError = false,
  bool isSuccess = false,
}) {
  if (message.isEmpty) return;
  final host = p.BannerHost.maybeOf(context);
  if (host != null) {
    host.show(
      message,
      level: isError
          ? p.BannerLevel.error
          : isSuccess
          ? p.BannerLevel.success
          : p.BannerLevel.info,
    );
    return;
  }
  final overlay = Overlay.maybeOf(context);
  if (overlay == null) return;
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (ctx) => Positioned(
      top: MediaQuery.paddingOf(ctx).top + 12,
      left: 20,
      right: 20,
      child: IgnorePointer(
        child: Center(
          child: ILinkGlassSurface(
            radius: 20,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Text(
              message,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: p.AppTextStyle.footnote.of(ctx, emphasized: true),
            ),
          ),
        ),
      ),
    ),
  );
  overlay.insert(entry);
  Timer(const Duration(seconds: 2), () {
    if (entry.mounted) entry.remove();
  });
}

/// Shimmer placeholder block backed by Prism's synchronized SkeletonPill.
class ILinkShimmer extends StatelessWidget {
  const ILinkShimmer({
    super.key,
    this.width = double.infinity,
    this.height = 16,
  });

  final double width;
  final double height;

  @override
  Widget build(BuildContext context) =>
      p.SkeletonPill(width: width, height: height);
}
