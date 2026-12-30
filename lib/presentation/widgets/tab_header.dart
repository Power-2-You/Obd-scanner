import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../core/theme/app_theme.dart';

/// The top of a tab: its title – the same size on every tab – and at most
/// two actions on the right. The account button comes last on every tab so
/// it never moves between them; scanner tabs (Faults, Mechanic) put the
/// connection pill before it. An optional [subtitle] runs under the title
/// at the page's full width.
///
/// The title sits beside the actions while its longest word fits there;
/// on a narrow phone or with large text the actions move above it and the
/// title takes the whole width, so a word is never broken.
///
/// Place it with [margin] from the screen's edges rather than inside the
/// page's side padding: the right inset leaves the account button's circle
/// flush with the page margin, exactly where the dashboard has it.
class TabHeader extends StatelessWidget {
  const TabHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.actions = const [],
  });

  final String title;
  final String? subtitle;

  /// Up to two 44-point actions, the account button last.
  final List<Widget> actions;

  /// Where a tab's header sits, as the dashboard's does.
  static const margin = EdgeInsets.fromLTRB(Space.screen, Space.s, Space.l, 0);

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final heading = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        // Its own node, so a button beside it never lends the title a tap.
        child: Semantics(
          container: true,
          header: true,
          child: Text(title, style: text.headlineMedium),
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (actions.isEmpty)
          heading
        else
          _TitleBesideActions(
            gap: Space.s,
            title: heading,
            // Chrome of a fixed size, like the dashboard's: its labels stop
            // growing at 130 % so the title keeps its room.
            actions: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.3,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // One 44-point line, so the account button sits in the
                  // same place on every tab. Only on the narrowest screen
                  // would the first action give way.
                  for (final a in actions.take(actions.length - 1))
                    Flexible(child: SizedBox(height: 44, child: a)),
                  SizedBox(height: 44, child: actions.last),
                ],
              ),
            ),
          ),
        if (subtitle case final words?) ...[
          const SizedBox(height: Space.xs),
          Padding(
            // Back in line with the page's own side margin.
            padding: const EdgeInsetsDirectional.only(
              end: Space.screen - Space.l,
            ),
            child: Text(
              words,
              style: text.bodyMedium?.copyWith(color: AppColors.muted),
            ),
          ),
        ],
      ],
    );
  }
}

/// [title] at the start and [actions] at the end of one line while the
/// title's longest word fits between them (it may wrap at spaces);
/// otherwise [actions] on a line of their own at the end, above [title] at
/// the full width.
class _TitleBesideActions extends MultiChildRenderObjectWidget {
  _TitleBesideActions({
    required Widget title,
    required Widget actions,
    required this.gap,
  }) : super(children: [title, actions]);

  final double gap;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderTitleBesideActions(
        gap: gap,
        textDirection: Directionality.of(context),
      );

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderTitleBesideActions renderObject,
  ) {
    renderObject
      ..gap = gap
      ..textDirection = Directionality.of(context);
  }
}

class _Slot extends ContainerBoxParentData<RenderBox> {}

class _RenderTitleBesideActions extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _Slot>,
        RenderBoxContainerDefaultsMixin<RenderBox, _Slot> {
  _RenderTitleBesideActions({required this._gap, required this._textDirection});

  double _gap;
  set gap(double value) {
    if (value == _gap) return;
    _gap = value;
    markNeedsLayout();
  }

  TextDirection _textDirection;
  set textDirection(TextDirection value) {
    if (value == _textDirection) return;
    _textDirection = value;
    markNeedsLayout();
  }

  RenderBox get _title => firstChild!;
  RenderBox get _actions => lastChild!;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _Slot) child.parentData = _Slot();
  }

  /// The title's width beside the actions, or null when its longest word
  /// would not fit there.
  double? _room(double width, double actionsWidth) {
    final room = width - _gap - actionsWidth;
    if (room <= 0) return null;
    return _title.getMinIntrinsicWidth(double.infinity) <= room ? room : null;
  }

  ({Size size, Offset title, Offset actions}) _layout(
    BoxConstraints constraints, {
    required Size Function(RenderBox child, BoxConstraints c) lay,
  }) {
    final width = constraints.maxWidth;
    final actions = lay(_actions, BoxConstraints(maxWidth: width));
    final room = _room(width, actions.width);
    final titleWidth = room ?? width;
    final title = lay(_title, BoxConstraints.tightFor(width: titleWidth));
    final rtl = _textDirection == TextDirection.rtl;
    final actionsX = rtl ? 0.0 : width - actions.width;
    if (room != null) {
      return (
        size: constraints.constrain(
          Size(width, math.max(title.height, actions.height)),
        ),
        title: Offset(rtl ? width - title.width : 0, 0),
        actions: Offset(actionsX, 0),
      );
    }
    return (
      size: constraints.constrain(Size(width, actions.height + title.height)),
      title: Offset(0, actions.height),
      actions: Offset(actionsX, 0),
    );
  }

  @override
  void performLayout() {
    final result = _layout(
      constraints,
      lay: (child, c) {
        child.layout(c, parentUsesSize: true);
        return child.size;
      },
    );
    (_title.parentData! as _Slot).offset = result.title;
    (_actions.parentData! as _Slot).offset = result.actions;
    size = result.size;
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      _layout(constraints, lay: (child, c) => child.getDryLayout(c)).size;

  @override
  double computeMinIntrinsicWidth(double height) => math.max(
    _title.getMinIntrinsicWidth(double.infinity),
    _actions.getMinIntrinsicWidth(double.infinity),
  );

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _title.getMaxIntrinsicWidth(double.infinity) +
      _gap +
      _actions.getMaxIntrinsicWidth(double.infinity);

  @override
  double computeMinIntrinsicHeight(double width) =>
      computeMaxIntrinsicHeight(width);

  @override
  double computeMaxIntrinsicHeight(double width) =>
      getDryLayout(BoxConstraints(maxWidth: width)).height;

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
