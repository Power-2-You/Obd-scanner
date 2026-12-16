import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../customer/customer_models.dart';
import '../../customer/customer_repository.dart';
import '../../customer/lead_service.dart';
import '../account/legal_links.dart';
import '../motion/reveal.dart';
import '../widgets/common.dart';
import '../widgets/haptics.dart';
import 'customer_widgets.dart';

/// Email sign-up for tips and new-product news. Placed at the foot of the Shop.
///
/// People without an account give an email address and tick a box. People with
/// an account (who have not chosen yet) tick the box and their account email is
/// used. The box is never pre-ticked, the wording beside it is the exact text
/// that gets recorded. The button is always there: pressed too early it says
/// what is missing (the email, or the tick) instead of sitting greyed out.
///
/// Renders nothing when there is no backend in this build, once the person is
/// subscribed, or when a signed-in person has already made their choice.
class EmailCaptureCard extends StatefulWidget {
  const EmailCaptureCard({super.key, this.source = 'shop'});

  /// Where the sign-up happened (recorded with the consent).
  final String source;

  @override
  State<EmailCaptureCard> createState() => _EmailCaptureCardState();
}

class _EmailCaptureCardState extends State<EmailCaptureCard> {
  final _email = TextEditingController();
  final _focus = FocusNode();
  bool _ticked = false;
  bool _busy = false;
  String? _problem;

  /// "Subscribe" was pressed and the email, or the tick, was missing.
  bool _emailMissing = false;
  bool _tickMissing = false;
  _Thanks? _thanks;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _email.dispose();
    _focus.dispose();
    super.dispose();
  }

  bool get _emailOk => CustomerValidation.email(_email.text);

  Future<void> _subscribe(
    CustomerRepository repo, {
    required bool account,
  }) async {
    if (_busy) return;
    final needEmail = !account && !_emailOk;
    final needTick = !_ticked;
    if (needEmail || needTick) {
      Haptics.warn();
      setState(() {
        _emailMissing = needEmail;
        _tickMissing = needTick;
        _problem = switch ((needEmail, needTick)) {
          (true, true) =>
            'Enter your email address and tick the box to subscribe.',
          (true, false) => 'Enter your email address to subscribe.',
          _ => 'Tick the box to agree, then subscribe.',
        };
      });
      if (needEmail) _focus.requestFocus();
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _problem = null;
      _emailMissing = false;
      _tickMissing = false;
    });
    _Thanks? thanks;
    String? problem;

    if (account) {
      final outcome = await repo.setConsent(
        CommunicationKind.marketingEmail,
        true,
        channel: widget.source,
      );
      switch (outcome) {
        case ConsentOutcome.applied || ConsentOutcome.unchanged:
          thanks = _Thanks(
            'You are subscribed',
            'We will email ${repo.email}. You can change this any time in '
                'Your profile.',
          );
        case ConsentOutcome.needsAccount:
          problem = 'Sign in to turn this on.';
        case ConsentOutcome.needsEmail || ConsentOutcome.needsPhone:
          problem = 'Your account needs an email address first.';
      }
    } else {
      final lead = readOptional<LeadService>(context);
      if (lead == null) {
        problem = 'Sign-up is not available right now.';
      } else {
        final result = await lead.subscribe(
          _email.text,
          source: widget.source,
          consent: _ticked,
        );
        switch (result.outcome) {
          case LeadOutcome.subscribed:
            thanks = const _Thanks(
              'Check your inbox',
              'Confirm your email address from the message we send you to '
                  'finish signing up.',
            );
          case LeadOutcome.alreadySubscribed:
            thanks = const _Thanks(
              'You are already on the list',
              'Nothing more to do. You can unsubscribe any time with the '
                  'link in any email.',
            );
          case LeadOutcome.invalid:
            problem = 'Check your email address and tick the box to continue.';
          case LeadOutcome.rateLimited:
            problem = 'Too many attempts just now. Try again in a few minutes.';
          case LeadOutcome.offline:
            problem =
                'You seem to be offline. Try again when you are '
                'connected.';
          case LeadOutcome.failed:
            problem = 'That did not go through. Try again in a moment.';
        }
      }
    }

    if (!mounted) return;
    if (thanks != null) {
      Haptics.success();
    } else {
      Haptics.warn();
    }
    setState(() {
      _busy = false;
      _thanks = thanks;
      _problem = problem;
    });
  }

  @override
  Widget build(BuildContext context) {
    final repo = watchOptional<CustomerRepository>(context);
    final lead = readOptional<LeadService>(context);
    if (repo == null || !repo.loaded) return const SizedBox.shrink();

    if (_thanks != null) return _frame(_ThanksView(_thanks!));

    final account = repo.hasAccount;
    if (account) {
      final email = CommunicationKind.marketingEmail;
      final asked = repo.consents[email].isRecorded;
      if (repo.email == null) return const SizedBox.shrink();
      // Someone who already said yes or no is not asked again here.
      if (asked && !repo.consentStale(email)) return const SizedBox.shrink();
    } else {
      if (lead == null || !lead.remote.isAvailable || repo.leadSubscribed) {
        return const SizedBox.shrink();
      }
    }

    final showEmailError =
        !account &&
        !_emailOk &&
        ((_email.text.isNotEmpty && !_focus.hasFocus) || _emailMissing);

    return _frame(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: const Text(
              'Tips and new products',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: BrandColors.white,
              ),
            ),
          ),
          const SizedBox(height: Space.xs),
          const Text(
            'Car-care tips and news about new products from My Garage Hero.',
            style: TextStyle(
              fontSize: 14,
              height: 1.45,
              color: BrandColors.muted,
            ),
          ),
          const SizedBox(height: Space.l),
          if (account)
            Text(
              'Sent to ${repo.email}',
              style: const TextStyle(
                fontSize: 14,
                color: BrandColors.lightGrey,
              ),
            )
          else
            TextField(
              controller: _email,
              focusNode: _focus,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              autocorrect: false,
              textInputAction: TextInputAction.done,
              onTapOutside: dismissKeyboard,
              onChanged: (_) => setState(() {
                _problem = null;
                _emailMissing = false;
              }),
              onSubmitted: (_) => _subscribe(repo, account: false),
              decoration: InputDecoration(
                labelText: 'Email address',
                errorText: showEmailError
                    ? (_email.text.trim().isEmpty
                          ? 'Enter your email address'
                          : 'Check this email address')
                    : null,
              ),
            ),
          const SizedBox(height: Space.s),
          _ConsentCheck(
            checked: _ticked,
            enabled: !_busy,
            missing: _tickMissing,
            text: account
                ? CommunicationConsentCopy.emailText
                : CommunicationConsentCopy.leadText,
            onChanged: (v) => setState(() {
              _ticked = v;
              _problem = null;
              _tickMissing = false;
            }),
          ),
          const SizedBox(height: Space.m),
          FilledButton(
            onPressed: _busy ? null : () => _subscribe(repo, account: account),
            child: _busy
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Subscribe'),
          ),
          if (_problem != null) ...[
            const SizedBox(height: Space.m),
            InfoNote(text: _problem!, icon: Icons.info_outline, live: true),
          ],
          Align(alignment: Alignment.centerLeft, child: LegalLink.privacy()),
        ],
      ),
    );
  }

  Widget _frame(Widget child) => SizedBox(
    width: double.infinity,
    child: Reveal(child: MghCard(child: child)),
  );
}

class _Thanks {
  const _Thanks(this.title, this.body);
  final String title;
  final String body;
}

class _ThanksView extends StatelessWidget {
  const _ThanksView(this.thanks);
  final _Thanks thanks;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const PopCheck(size: 40),
        const SizedBox(width: Space.l),
        Expanded(
          child: Semantics(
            liveRegion: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  thanks.title,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: BrandColors.white,
                  ),
                ),
                const SizedBox(height: Space.xs),
                Text(
                  thanks.body,
                  style: const TextStyle(
                    fontSize: 14,
                    height: 1.45,
                    color: BrandColors.muted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// The unticked box and the exact words the person agrees to. The whole row is
/// tappable.
class _ConsentCheck extends StatelessWidget {
  const _ConsentCheck({
    required this.checked,
    required this.enabled,
    required this.text,
    required this.onChanged,
    this.missing = false,
  });

  final bool checked;
  final bool enabled;
  final String text;
  final ValueChanged<bool> onChanged;

  /// Subscribe was pressed before the box was ticked: tint the row.
  final bool missing;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      checked: checked,
      label: text,
      excludeSemantics: true,
      onTap: enabled ? () => onChanged(!checked) : null,
      child: Material(
        color: missing
            ? BrandColors.caution.withValues(alpha: 0.12)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(AppTheme.radiusControl),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppTheme.radiusControl),
          onTap: enabled
              ? () {
                  Haptics.select();
                  onChanged(!checked);
                }
              : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: Space.xs),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Checkbox(
                  value: checked,
                  onChanged: enabled ? (v) => onChanged(v ?? false) : null,
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(
                      top: Space.m,
                      right: Space.xs,
                    ),
                    child: Text(
                      text,
                      style: const TextStyle(
                        fontSize: 14,
                        height: 1.45,
                        color: BrandColors.lightGrey,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
