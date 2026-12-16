import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../customer/customer_repository.dart';
import '../../customer/profile_questions.dart';
import '../../customer/profile_step.dart';
import '../motion/motion.dart';
import '../motion/reveal.dart';
import '../widgets/brand.dart';
import '../widgets/common.dart';
import '../widgets/haptics.dart';
import 'customer_profile_screen.dart';
import 'customer_widgets.dart';
import 'register_product_screen.dart';

export 'customer_moments.dart';
export 'email_capture_card.dart';

/// One dismissible "finish your profile" card: the next best step (register
/// your IQ, answer one question, add your email). Placed at the top of Garage
/// and on the Account screen. Renders nothing when there is nothing to ask,
/// when it has been snoozed, or before the profile has loaded.
///
/// It only ever asks one thing, always has an equally easy "Maybe later", and
/// stays quiet for days after it has been used or closed. Both choices are the
/// same quiet tonal button: the screen it sits on (Garage, Account) already has
/// its own gold primary action, and this is a second ask, not the main one.
class ProfileNudgeCard extends StatefulWidget {
  const ProfileNudgeCard({super.key});

  @override
  State<ProfileNudgeCard> createState() => _ProfileNudgeCardState();
}

class _ProfileNudgeCardState extends State<ProfileNudgeCard> {
  static const _later = 'Maybe later';

  /// The step being worked on. While set it stays on screen even though the
  /// repository has already moved on to the next one.
  ProfileStep? _held;

  /// Set once the person has acted: the card says thanks, then fades away.
  String? _thanks;

  final _picked = <String>{};
  final _email = TextEditingController();
  String? _emailError;
  Timer? _leave;

  @override
  void dispose() {
    _leave?.cancel();
    _email.dispose();
    super.dispose();
  }

  // ----------------------------------------------------------------- actions --

  void _finish(String thanks) {
    _leave?.cancel();
    setState(() => _thanks = thanks);
    Haptics.success();
    final wait = Motion.reduced(context)
        ? const Duration(milliseconds: 900)
        : const Duration(milliseconds: 1500);
    _leave = Timer(wait, () {
      if (!mounted) return;
      setState(() {
        _held = null;
        _thanks = null;
        _picked.clear();
      });
    });
  }

  Future<void> _answer(
    CustomerRepository repo,
    AnswerQuestion step,
    List<String> ids,
  ) async {
    setState(() => _held = step);
    final saved = await repo.saveAnswer(step.question.id, ids);
    if (!mounted) return;
    if (!saved) {
      setState(() => _held = null);
      return;
    }
    _finish('Thanks, saved.');
  }

  Future<void> _snooze(CustomerRepository repo, ProfileStep step) async {
    _picked.clear();
    await repo.snoozeStep(step);
  }

  /// Opens [open] with the card held in place, then starts the quiet period
  /// whether or not the person finished.
  Future<void> _visit(
    CustomerRepository repo,
    ProfileStep step,
    Future<void> Function() open, {
    required bool Function() done,
    required String thanks,
  }) async {
    setState(() => _held = step);
    await open();
    if (!mounted) return;
    await repo.snoozeStep(step);
    if (!mounted) return;
    if (done()) {
      _finish(thanks);
    } else {
      setState(() => _held = null);
    }
  }

  Future<void> _saveEmail(CustomerRepository repo, ProfileStep step) async {
    final result = await repo.updateDetails(email: _email.text);
    if (!mounted) return;
    final problem = result.errors[DetailsField.email];
    if (problem != null) {
      setState(() => _emailError = problem);
      Haptics.warn();
      return;
    }
    setState(() {
      _emailError = null;
      _held = step;
    });
    await repo.snoozeStep(step);
    if (!mounted) return;
    _finish('Thanks, saved.');
  }

  // -------------------------------------------------------------------- build --

  @override
  Widget build(BuildContext context) {
    final repo = watchOptional<CustomerRepository>(context);
    final reaches = productsReachUs(context);
    if (repo == null || !repo.loaded) return const SizedBox.shrink();
    final step = _held ?? repo.nextStep();
    final reduced = Motion.reduced(context);
    final quick = reduced ? Duration.zero : Motion.base;

    return SmoothSize(
      child: AnimatedSwitcher(
        duration: quick,
        child: step == null
            ? const SizedBox(
                key: ValueKey('nudge-none'),
                width: double.infinity,
              )
            : KeyedSubtree(
                key: ValueKey('nudge-${step.key}'),
                child: Reveal(
                  child: _card(context, repo, step, reaches: reaches),
                ),
              ),
      ),
    );
  }

  /// [reaches]: a product added here reaches My Garage Hero (see
  /// [productsReachUs]). Only then is adding one called registering it.
  Widget _card(
    BuildContext context,
    CustomerRepository repo,
    ProfileStep step, {
    required bool reaches,
  }) {
    if (_thanks != null) {
      return _Shell(
        onClose: null,
        child: Row(
          children: [
            const PopCheck(size: 36),
            const SizedBox(width: Space.m),
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Text(
                  _thanks!,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: BrandColors.white,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }
    return switch (step) {
      RegisterProduct() => _Shell(
        onClose: repo.dismissNudge,
        leading: CompletenessRing(
          percent: repo.completeness,
          size: 48,
          child: const MghMark(size: 22),
        ),
        title: reaches ? 'Register your IQ' : 'Save your IQ’s details',
        body: reaches
            ? 'Keep your purchase details on file so support is quick.'
            : 'Keep its serial number and purchase date on this phone – '
                  'handy for a warranty claim.',
        footer: EqualChoice(
          tonal: true,
          yesLabel: reaches ? 'Register' : 'Add details',
          noLabel: _later,
          onYes: () {
            final before = repo.products.length;
            _visit(
              repo,
              step,
              () => RegisterProductScreen.open(context, source: 'nudge'),
              done: () => repo.products.length > before,
              thanks: reaches
                  ? 'Thanks, you are registered.'
                  : 'Saved on this phone.',
            );
          },
          onNo: () => _snooze(repo, step),
        ),
      ),
      final AnswerQuestion ask => _Shell(
        onClose: repo.dismissNudge,
        eyebrow: 'Quick question',
        title: ask.question.title,
        body: ask.question.hint,
        footer: _QuestionFooter(
          question: ask.question,
          picked: _picked,
          onPick: (id) {
            if (ask.question.multi) {
              setState(() {
                if (!_picked.remove(id)) _picked.add(id);
              });
            } else {
              _answer(repo, ask, [id]);
            }
          },
          onSave: () => _answer(repo, ask, _picked.toList()),
          onLater: () => _snooze(repo, ask),
        ),
      ),
      AddEmail() => _Shell(
        onClose: repo.dismissNudge,
        title: 'Add your email',
        body: 'It stays on this phone unless you choose to share it.',
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              autocorrect: false,
              textInputAction: TextInputAction.done,
              onTapOutside: dismissKeyboard,
              onChanged: (_) {
                if (_emailError != null) setState(() => _emailError = null);
              },
              onSubmitted: (_) => _saveEmail(repo, step),
              decoration: optionalField('Email address', error: _emailError),
            ),
            const SizedBox(height: Space.m),
            EqualChoice(
              tonal: true,
              yesLabel: 'Save',
              noLabel: _later,
              onYes: () => _saveEmail(repo, step),
              onNo: () => _snooze(repo, step),
            ),
          ],
        ),
      ),
      CompleteDetails() => _Shell(
        onClose: repo.dismissNudge,
        title: 'Finish your details',
        body:
            'Add your first name and where you are. Both are optional, and '
            'you choose what to share.',
        footer: EqualChoice(
          tonal: true,
          yesLabel: 'Add details',
          noLabel: _later,
          onYes: () {
            final before = repo.completeness;
            _visit(
              repo,
              step,
              () => CustomerProfileScreen.open(context),
              done: () => repo.completeness > before,
              thanks: 'Thanks, saved.',
            );
          },
          onNo: () => _snooze(repo, step),
        ),
      ),
    };
  }
}

/// The flat card every step shares: optional leading ring, a heading, one line
/// of explanation, the controls, and a small close button.
class _Shell extends StatelessWidget {
  const _Shell({
    required this.onClose,
    this.leading,
    this.eyebrow,
    this.title,
    this.body,
    this.footer,
    this.child,
  });

  final VoidCallback? onClose;
  final Widget? leading;
  final String? eyebrow;
  final String? title;
  final String? body;
  final Widget? footer;

  /// Replaces the heading block (used by the thanks state).
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: MghCard(
        padding: const EdgeInsets.fromLTRB(
          Space.screen,
          Space.l,
          Space.s,
          Space.screen,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (leading != null) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: Space.xs),
                    child: leading,
                  ),
                  const SizedBox(width: Space.l),
                ],
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: Space.xs + 2),
                    child:
                        child ??
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (eyebrow != null) ...[
                              Text(
                                eyebrow!,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: BrandColors.muted,
                                ),
                              ),
                              const SizedBox(height: Space.xs),
                            ],
                            Semantics(
                              header: true,
                              child: Text(
                                title!,
                                style: const TextStyle(
                                  fontSize: 17,
                                  height: 1.3,
                                  fontWeight: FontWeight.w600,
                                  color: BrandColors.white,
                                ),
                              ),
                            ),
                            if (body != null) ...[
                              const SizedBox(height: Space.xs),
                              Text(
                                body!,
                                style: const TextStyle(
                                  fontSize: 14,
                                  height: 1.45,
                                  color: BrandColors.muted,
                                ),
                              ),
                            ],
                          ],
                        ),
                  ),
                ),
                if (onClose != null)
                  SizedBox.square(
                    dimension: 44,
                    child: IconButton(
                      tooltip: 'Hide this for now',
                      onPressed: () {
                        Haptics.tap();
                        onClose!();
                      },
                      icon: const Icon(
                        Icons.close_rounded,
                        size: 18,
                        color: BrandColors.faint,
                      ),
                    ),
                  )
                else
                  const SizedBox(width: Space.m),
              ],
            ),
            if (footer != null) ...[
              const SizedBox(height: Space.l),
              Padding(
                padding: const EdgeInsets.only(right: Space.m),
                child: footer,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The answers as quiet chips. Single-choice saves on tap. Multiple-choice
/// collects taps and saves once.
class _QuestionFooter extends StatelessWidget {
  const _QuestionFooter({
    required this.question,
    required this.picked,
    required this.onPick,
    required this.onSave,
    required this.onLater,
  });

  final ProfileQuestion question;
  final Set<String> picked;
  final ValueChanged<String> onPick;
  final VoidCallback onSave;
  final VoidCallback onLater;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: Space.s,
          runSpacing: Space.s,
          children: [
            for (final o in question.options)
              OptionChip(
                label: o.label,
                selected: picked.contains(o.id),
                onTap: () => onPick(o.id),
              ),
          ],
        ),
        const SizedBox(height: Space.m),
        if (question.multi)
          EqualChoice(
            tonal: true,
            yesLabel: 'Save answer',
            noLabel: _ProfileNudgeCardState._later,
            onYes: picked.isEmpty ? null : onSave,
            onNo: onLater,
          )
        else
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: onLater,
              style: TextButton.styleFrom(
                foregroundColor: BrandColors.lightGrey,
                minimumSize: const Size(44, 44),
                padding: const EdgeInsets.symmetric(horizontal: Space.s),
              ),
              child: const Text(_ProfileNudgeCardState._later),
            ),
          ),
      ],
    );
  }
}
