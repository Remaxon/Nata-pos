import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../auth/providers/session_provider.dart';
import '../../catalog/providers/product_search_provider.dart';
import '../../navigation/providers/navigation_provider.dart';
import '../domain/tour_models.dart';
import '../providers/onboarding_tour_provider.dart';

const Color _kTourBackdropColor = Color(0xA60F172A);
const int _kMaxMeasureRetries = 6;
const double _kPointerAreaExtent = 34.0;
const double _kCardMarginH = 16.0;
const double _kCardSafeGap = 12.0;
const double _kCardMaxWidth = 360.0;

/// Overlay panduan interaktif pengguna baru (kartu sambutan + spotlight cutout
/// + kursor penunjuk beranimasi halus) yang membungkus `AdaptiveShellScreen`.
class OnboardingTourOverlay extends ConsumerStatefulWidget {
  const OnboardingTourOverlay({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<OnboardingTourOverlay> createState() =>
      _OnboardingTourOverlayState();
}

class _OnboardingTourOverlayState extends ConsumerState<OnboardingTourOverlay>
    with SingleTickerProviderStateMixin {
  final GlobalKey _overlayStackKey = GlobalKey(debugLabel: 'tour_overlay_root');
  late final AnimationController _pointerController;

  Rect? _targetRect;
  String? _measuredKey;
  int _measureRetries = 0;
  bool _measureScheduled = false;

  @override
  void initState() {
    super.initState();
    _pointerController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 750),
    );
  }

  @override
  void dispose() {
    _pointerController.dispose();
    super.dispose();
  }

  void _syncPointerAnimation({
    required bool shouldAnimate,
  }) {
    if (shouldAnimate) {
      if (!_pointerController.isAnimating) {
        _pointerController.repeat(reverse: true);
      }
    } else {
      if (_pointerController.isAnimating || _pointerController.value != 0.0) {
        _pointerController.stop();
        _pointerController.value = 0.0;
      }
    }
  }

  void _scheduleMeasure({
    required String stepKey,
    required TourStepSpec step,
  }) {
    if (_measuredKey != stepKey) {
      _measuredKey = stepKey;
      _measureRetries = 0;
    }
    if (_measureScheduled) return;
    _measureScheduled = true;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measureScheduled = false;
      if (!mounted) return;

      final tourState = ref.read(onboardingTourProvider);
      if (tourState.phase != OnboardingTourPhase.active) return;

      final measured = _measureTargetRect(step);
      if (measured != null) {
        if (_targetRect != measured) {
          setState(() => _targetRect = measured);
        }
        return;
      }

      if (_measureRetries < _kMaxMeasureRetries) {
        _measureRetries++;
        _scheduleMeasure(stepKey: stepKey, step: step);
      } else if (_targetRect != null) {
        setState(() => _targetRect = null);
      }
    });
  }

  Rect? _measureTargetRect(TourStepSpec step) {
    final overlayContext = _overlayStackKey.currentContext;
    final targetKey = ref.read(tourTargetRegistryProvider).keyFor(step.targetId);
    final targetContext = targetKey.currentContext;
    if (overlayContext == null || targetContext == null) return null;

    final overlayBox = overlayContext.findRenderObject() as RenderBox?;
    final targetBox = targetContext.findRenderObject() as RenderBox?;
    if (overlayBox == null ||
        targetBox == null ||
        !overlayBox.attached ||
        !targetBox.attached ||
        !overlayBox.hasSize ||
        !targetBox.hasSize) {
      return null;
    }

    final overlaySize = overlayBox.size;
    if (overlaySize.width <= 12 || overlaySize.height <= 12) return null;

    final topLeft = targetBox.localToGlobal(Offset.zero, ancestor: overlayBox);
    final raw = topLeft & targetBox.size;
    if (raw.width <= 0 || raw.height <= 0) return null;

    final pad = step.highlightPadding;
    final left = (raw.left - pad.left).clamp(6.0, overlaySize.width - 12.0);
    final top = (raw.top - pad.top).clamp(6.0, overlaySize.height - 12.0);
    final right = (raw.right + pad.right).clamp(
      left + 12.0,
      overlaySize.width - 6.0,
    );
    var bottom = (raw.bottom + pad.bottom).clamp(
      top + 12.0,
      overlaySize.height - 6.0,
    );

    if (step.maxHighlightHeight != null) {
      final maxH = math.min(step.maxHighlightHeight!, overlaySize.height * 0.42);
      if (bottom - top > maxH) {
        bottom = top + maxH;
      }
    }

    return Rect.fromLTRB(left, top, right, bottom);
  }

  void _handleBackPressed(OnboardingTourState tourState) {
    final notifier = ref.read(onboardingTourProvider.notifier);
    if (tourState.phase == OnboardingTourPhase.welcome) {
      notifier.skipTour();
      return;
    }
    if (tourState.phase == OnboardingTourPhase.active) {
      if (tourState.currentIndex > 0) {
        notifier.previousStep();
      } else {
        notifier.skipTour();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tourState = ref.watch(onboardingTourProvider);
    final session = ref.watch(sessionProvider);
    final activeTab = ref.watch(navigationTabProvider);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final viewportSize = MediaQuery.sizeOf(context);
    final padding = MediaQuery.paddingOf(context);

    final storeHasProducts = tourState.phase == OnboardingTourPhase.active
        ? (ref.watch(storeCatalogProvider).value ?? const []).isNotEmpty
        : false;

    final steps = buildOnboardingTourSteps(
      isMaster: tourState.isMaster,
      storeHasProducts: storeHasProducts,
    );
    final safeIndex = tourState.currentIndex.clamp(0, steps.length - 1);
    final currentStep = steps[safeIndex];

    final shouldAnimate =
        tourState.phase == OnboardingTourPhase.active && !disableAnimations;
    _syncPointerAnimation(shouldAnimate: shouldAnimate);

    if (tourState.phase == OnboardingTourPhase.active) {
      final stepKey =
          '${tourState.isMaster}_${safeIndex}_${activeTab.name}_${storeHasProducts}_${viewportSize.width.round()}x${viewportSize.height.round()}';
      _scheduleMeasure(stepKey: stepKey, step: currentStep);
    } else if (_measuredKey != null || _targetRect != null) {
      _measuredKey = null;
      _targetRect = null;
      _measureRetries = 0;
    }

    final storeName = session.store?.storeName ?? 'NATA POS';

    return PopScope(
      canPop: !tourState.isVisible,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _handleBackPressed(tourState);
        }
      },
      child: Stack(
        key: _overlayStackKey,
        children: [
          widget.child,
          if (tourState.phase == OnboardingTourPhase.welcome)
            _WelcomeTourBackdrop(
              storeName: storeName,
              isMaster: tourState.isMaster,
              onSkip: () => ref.read(onboardingTourProvider.notifier).skipTour(),
              onStart: () =>
                  ref.read(onboardingTourProvider.notifier).startTour(),
            ),
          if (tourState.phase == OnboardingTourPhase.active)
            _ActiveSpotlightLayer(
              step: currentStep,
              stepIndex: safeIndex,
              totalSteps: steps.length,
              targetRect: _targetRect,
              safePadding: padding,
              pointerAnimation: _pointerController,
              onSkip: () => ref.read(onboardingTourProvider.notifier).skipTour(),
              onPrevious: safeIndex > 0
                  ? () =>
                        ref.read(onboardingTourProvider.notifier).previousStep()
                  : null,
              onNext: () => ref.read(onboardingTourProvider.notifier).nextStep(),
            ),
        ],
      ),
    );
  }
}

class _WelcomeTourBackdrop extends StatelessWidget {
  const _WelcomeTourBackdrop({
    required this.storeName,
    required this.isMaster,
    required this.onSkip,
    required this.onStart,
  });

  final String storeName;
  final bool isMaster;
  final VoidCallback onSkip;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final stepSummary = isMaster
        ? '10 langkah interaktif lintas 4 tab'
        : '8 langkah interaktif lintas 3 tab';

    return Positioned.fill(
      child: Material(
        color: _kTourBackdropColor,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {},
          child: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: _kCardMaxWidth),
                  child: Container(
                    key: const Key('tour_welcome_card'),
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: NataColors.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: NataColors.border),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 48,
                              height: 48,
                              decoration: BoxDecoration(
                                color: NataColors.primarySoft,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              alignment: Alignment.center,
                              child: const Icon(
                                LucideIcons.bookOpen,
                                color: NataColors.primary,
                                size: 24,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Selamat datang di $storeName',
                                    style: NataTextStyles.title.copyWith(
                                      fontSize: 17,
                                      fontWeight: FontWeight.w700,
                                      color: NataColors.textPrimary,
                                      height: 1.25,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    stepSummary,
                                    style: NataTextStyles.caption.copyWith(
                                      fontWeight: FontWeight.w600,
                                      color: NataColors.primaryDark,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Text(
                          'Ikuti panduan singkat sekitar 1 menit untuk mengenal tombol penting kasir, barang, dan transaksi.',
                          style: NataTextStyles.body.copyWith(
                            fontSize: 13.5,
                            color: NataColors.textSecondary,
                            height: 1.45,
                          ),
                        ),
                        const SizedBox(height: 20),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton(
                                key: const Key('tour_welcome_skip_button'),
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(0, 48),
                                ),
                                onPressed: onSkip,
                                child: const Text('Lewati'),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              flex: 2,
                              child: FilledButton(
                                key: const Key('tour_welcome_start_button'),
                                style: FilledButton.styleFrom(
                                  minimumSize: const Size(0, 48),
                                ),
                                onPressed: onStart,
                                child: const Text('Mulai Panduan'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ActiveSpotlightLayer extends StatelessWidget {
  const _ActiveSpotlightLayer({
    required this.step,
    required this.stepIndex,
    required this.totalSteps,
    required this.targetRect,
    required this.safePadding,
    required this.pointerAnimation,
    required this.onSkip,
    required this.onPrevious,
    required this.onNext,
  });

  final TourStepSpec step;
  final int stepIndex;
  final int totalSteps;
  final Rect? targetRect;
  final EdgeInsets safePadding;
  final Animation<double> pointerAnimation;
  final VoidCallback onSkip;
  final VoidCallback? onPrevious;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final isLastStep = stepIndex >= totalSteps - 1;

    return Positioned.fill(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = constraints.biggest;
          final safeTop = safePadding.top + _kCardSafeGap;
          final safeBottom = safePadding.bottom + _kCardSafeGap;
          final rect = targetRect;

          final tooltipCard = _TourTooltipCard(
            step: step,
            stepIndex: stepIndex,
            totalSteps: totalSteps,
            isLastStep: isLastStep,
            onSkip: onSkip,
            onPrevious: onPrevious,
            onNext: onNext,
          );

          if (rect == null) {
            return Material(
              color: Colors.transparent,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {},
                      child: const ColoredBox(color: _kTourBackdropColor),
                    ),
                  ),
                  SafeArea(
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(_kCardMarginH),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: _kCardMaxWidth,
                            maxHeight: math.max(
                              160.0,
                              size.height - safeTop - safeBottom - 32.0,
                            ),
                          ),
                          child: tooltipCard,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          }

          final isSideRailTarget = size.width >= 600 && rect.center.dx < 110;
          final spaceBelow = (size.height - safeBottom) - rect.bottom;
          final spaceAbove = rect.top - safeTop;
          final placeBelow = !isSideRailTarget && spaceBelow >= spaceAbove;

          Widget positionedCard;
          Widget pointerWidget;

          if (isSideRailTarget) {
            final cardLeft = math.min(
              rect.right + _kPointerAreaExtent + 6,
              math.max(_kCardMarginH, size.width - 280),
            );
            final maxCardWidth = math.min(
              _kCardMaxWidth,
              math.max(220.0, size.width - cardLeft - _kCardMarginH),
            );
            final maxCardHeight = math.max(
              140.0,
              size.height - safeTop - safeBottom,
            );
            final estimatedCenterTop = (rect.center.dy - 110.0)
                .clamp(
                  safeTop,
                  math.max(safeTop, size.height - safeBottom - 260.0),
                )
                .toDouble();

            positionedCard = Positioned(
              left: cardLeft,
              top: estimatedCenterTop,
              width: maxCardWidth,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: maxCardHeight),
                child: tooltipCard,
              ),
            );

            final pointerTop = (rect.center.dy - 14.0)
                .clamp(
                  safeTop,
                  math.max(safeTop, size.height - safeBottom - 28.0),
                )
                .toDouble();
            pointerWidget = Positioned(
              left: rect.right + 2,
              top: pointerTop,
              width: 28,
              height: 28,
              child: IgnorePointer(
                child: _AnimatedCursorPointer(
                  animation: pointerAnimation,
                  direction: AxisDirection.left,
                ),
              ),
            );
          } else {
            final cardWidth = math.min(
              _kCardMaxWidth,
              math.max(220.0, size.width - (_kCardMarginH * 2)),
            );
            final centeredLeft = (rect.center.dx - (cardWidth / 2))
                .clamp(
                  _kCardMarginH,
                  math.max(_kCardMarginH, size.width - cardWidth - _kCardMarginH),
                )
                .toDouble();
            final pointerLeft = (rect.center.dx - 14.0)
                .clamp(
                  _kCardMarginH + 10.0,
                  math.max(
                    _kCardMarginH + 10.0,
                    size.width - _kCardMarginH - 38.0,
                  ),
                )
                .toDouble();
            final fullSafeHeight = math.max(
              140.0,
              size.height - safeTop - safeBottom,
            );
            const double minCardSpace = 240.0;

            if (placeBelow) {
              final rawCardTop = rect.bottom + _kPointerAreaExtent + 4;
              final availableBelow = (size.height - safeBottom) - rawCardTop;
              final hasEnoughBelow = availableBelow >= minCardSpace;
              final maxCardHeight = hasEnoughBelow
                  ? availableBelow
                  : math.min(fullSafeHeight, 290.0);

              positionedCard = Positioned(
                left: centeredLeft,
                top: hasEnoughBelow ? rawCardTop : null,
                bottom: hasEnoughBelow ? null : safeBottom,
                width: cardWidth,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: maxCardHeight),
                  child: tooltipCard,
                ),
              );
              pointerWidget = Positioned(
                left: pointerLeft,
                top: (rect.bottom + 2.0)
                    .clamp(
                      safeTop,
                      math.max(safeTop, size.height - safeBottom - 30.0),
                    )
                    .toDouble(),
                width: 28,
                height: 28,
                child: IgnorePointer(
                  child: _AnimatedCursorPointer(
                    animation: pointerAnimation,
                    direction: AxisDirection.up,
                  ),
                ),
              );
            } else {
              final rawBottomOffset =
                  (size.height - rect.top) + _kPointerAreaExtent + 4;
              final availableAbove =
                  (rect.top - _kPointerAreaExtent - 4) - safeTop;
              final hasEnoughAbove = availableAbove >= minCardSpace;
              final maxCardHeight = hasEnoughAbove
                  ? availableAbove
                  : math.min(fullSafeHeight, 290.0);

              positionedCard = Positioned(
                left: centeredLeft,
                top: hasEnoughAbove ? null : safeTop,
                bottom: hasEnoughAbove
                    ? rawBottomOffset
                          .clamp(
                            safeBottom,
                            math.max(
                              safeBottom,
                              size.height - safeTop - maxCardHeight,
                            ),
                          )
                          .toDouble()
                    : null,
                width: cardWidth,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: maxCardHeight),
                  child: tooltipCard,
                ),
              );
              pointerWidget = Positioned(
                left: pointerLeft,
                top: (rect.top - 30.0)
                    .clamp(
                      safeTop,
                      math.max(safeTop, size.height - safeBottom - 30.0),
                    )
                    .toDouble(),
                width: 28,
                height: 28,
                child: IgnorePointer(
                  child: _AnimatedCursorPointer(
                    animation: pointerAnimation,
                    direction: AxisDirection.down,
                  ),
                ),
              );
            }
          }

          return Material(
            color: Colors.transparent,
            child: Stack(
              children: [
                // Backdrop gelap berlubang yang menyerap sentuhan di luar sorotan.
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {},
                    child: CustomPaint(
                      painter: _SpotlightBackdropPainter(
                        targetRect: rect,
                        radius: step.highlightRadius,
                      ),
                    ),
                  ),
                ),

                // Area ketuk aman tepat di atas tombol/fitur yang disorot.
                Positioned.fromRect(
                  rect: rect,
                  child: Semantics(
                    button: true,
                    label: step.actionHint,
                    child: GestureDetector(
                      key: const Key('tour_spotlight_target_tap'),
                      behavior: HitTestBehavior.opaque,
                      onTap: onNext,
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),

                // Kursor / penunjuk vektor beranimasi halus.
                pointerWidget,

                // Kartu penjelasan langkah.
                positionedCard,
              ],
            ),
          );
        },
      ),
    );
  }
}

class _TourTooltipCard extends StatelessWidget {
  const _TourTooltipCard({
    required this.step,
    required this.stepIndex,
    required this.totalSteps,
    required this.isLastStep,
    required this.onSkip,
    required this.onPrevious,
    required this.onNext,
  });

  final TourStepSpec step;
  final int stepIndex;
  final int totalSteps;
  final bool isLastStep;
  final VoidCallback onSkip;
  final VoidCallback? onPrevious;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final progress = (stepIndex + 1) / totalSteps;

    return Container(
      key: const Key('tour_tooltip_card'),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
      decoration: BoxDecoration(
        color: NataColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: NataColors.border, width: 1),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Langkah ${stepIndex + 1} dari $totalSteps',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: NataTextStyles.caption.copyWith(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: NataColors.primary,
                    fontFeatures: NataTextStyles.tabularFigures,
                  ),
                ),
              ),
              TextButton(
                key: const Key('tour_skip_button'),
                style: TextButton.styleFrom(
                  foregroundColor: NataColors.textSecondary,
                  minimumSize: const Size(44, 38),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: onSkip,
                child: const Text('Lewati'),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 4,
              color: NataColors.primary,
              backgroundColor: NataColors.primarySoft,
            ),
          ),
          const SizedBox(height: 10),
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    step.title,
                    style: NataTextStyles.title.copyWith(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: NataColors.textPrimary,
                      height: 1.25,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    step.description,
                    style: NataTextStyles.body.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w400,
                      color: NataColors.textSecondary,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    step.actionHint,
                    style: NataTextStyles.caption.copyWith(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: NataColors.primaryDark,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 8,
            children: [
              if (onPrevious != null)
                OutlinedButton(
                  key: const Key('tour_prev_button'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(76, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                  ),
                  onPressed: onPrevious,
                  child: const Text('Kembali'),
                ),
              FilledButton(
                key: const Key('tour_next_button'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(88, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                ),
                onPressed: onNext,
                child: Text(isLastStep ? 'Selesai' : 'Lanjut'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SpotlightBackdropPainter extends CustomPainter {
  const _SpotlightBackdropPainter({
    required this.targetRect,
    required this.radius,
  });

  final Rect targetRect;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final cutout = RRect.fromRectAndRadius(targetRect, Radius.circular(radius));
    final path = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addRRect(cutout);

    canvas.drawPath(path, Paint()..color = _kTourBackdropColor);

    // Ring luar putih halus agar sorotan tetap jelas di atas header biru solid.
    final outerRingPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = Colors.white.withValues(alpha: 0.9);
    canvas.drawRRect(cutout.inflate(2.0), outerRingPaint);

    final borderPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..color = NataColors.primary;
    canvas.drawRRect(cutout, borderPaint);
  }

  @override
  bool shouldRepaint(covariant _SpotlightBackdropPainter oldDelegate) {
    return oldDelegate.targetRect != targetRect || oldDelegate.radius != radius;
  }
}

class _AnimatedCursorPointer extends StatelessWidget {
  const _AnimatedCursorPointer({
    required this.animation,
    required this.direction,
  });

  final Animation<double> animation;
  final AxisDirection direction;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      builder: (context, child) {
        final delta = animation.value * 5.0;
        final offset = switch (direction) {
          AxisDirection.up => Offset(0, delta),
          AxisDirection.down => Offset(0, -delta),
          AxisDirection.left => Offset(delta, 0),
          AxisDirection.right => Offset(-delta, 0),
        };
        return Transform.translate(offset: offset, child: child);
      },
      child: CustomPaint(
        size: const Size(28, 28),
        painter: _CursorArrowPainter(direction: direction),
      ),
    );
  }
}

class _CursorArrowPainter extends CustomPainter {
  const _CursorArrowPainter({required this.direction});

  final AxisDirection direction;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    final angle = switch (direction) {
      AxisDirection.up => 0.0,
      AxisDirection.right => math.pi / 2,
      AxisDirection.down => math.pi,
      AxisDirection.left => -math.pi / 2,
    };
    canvas.rotate(angle);
    canvas.translate(-size.width / 2, -size.height / 2);

    final w = size.width;
    final h = size.height;
    final arrow = Path()
      ..moveTo(w * 0.5, h * 0.08)
      ..lineTo(w * 0.88, h * 0.66)
      ..lineTo(w * 0.61, h * 0.62)
      ..lineTo(w * 0.61, h * 0.92)
      ..lineTo(w * 0.39, h * 0.92)
      ..lineTo(w * 0.39, h * 0.62)
      ..lineTo(w * 0.12, h * 0.66)
      ..close();

    canvas.drawPath(
      arrow,
      Paint()
        ..color = NataColors.primary
        ..style = PaintingStyle.fill,
    );
    canvas.drawPath(
      arrow,
      Paint()
        ..color = NataColors.surface
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeJoin = StrokeJoin.round,
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _CursorArrowPainter oldDelegate) {
    return oldDelegate.direction != direction;
  }
}
