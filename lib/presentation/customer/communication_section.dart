import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../account/account_controller.dart';
import '../../core/privacy/consent_repository.dart';
import '../widgets/design_system.dart';
import '../../customer/customer_models.dart';
import '../../customer/customer_repository.dart';
import '../../customer/lead_service.dart';
import '../account/auth_screen.dart';
import 'customer_widgets.dart';

final _day = DateFormat('d MMM yyyy');

/// Who may contact you. Three separate switches, all off until you turn them
/// on, each showing the exact words you agree to, who is asking and which
/// version of the wording it is.
///
/// Choices are kept with an account. Without one this shows what a guest can
/// do instead: the email sign-up from the Shop, and how to take it back. A
/// build with no accounts at all says plainly that email and text updates
/// are not offered, and promises nothing.
class CommunicationSection extends StatefulWidget {
  const CommunicationSection({super.key});

  @override
  State<CommunicationSection> createState() => _CommunicationSectionState();
}

class _CommunicationSectionState extends State<CommunicationSection> {
  final _notes = <CommunicationKind, String>{};
  bool _explainOffers = false;
  bool _leaving = false;

  Future<void> _set(
    CustomerRepository repo,
    CommunicationKind kind,
    bool on,
  ) async {
    setState(() => _notes.remove(kind));
    final outcome = await repo.setConsent(kind, on, channel: 'app');
    if (!mounted) return;
    final note = switch (outcome) {
      ConsentOutcome.needsAccount => 'Sign in to turn this on.',
      ConsentOutcome.needsEmail => 'Your account needs an email address first.',
      ConsentOutcome.needsPhone => 'Add and save a mobile number first.',
      ConsentOutcome.applied || ConsentOutcome.unchanged => null,
    };
    if (note != null) setState(() => _notes[kind] = note);
  }

  Future<void> _unsubscribe(LeadService lead) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _leaving = true);
    final result = await lead.unsubscribe();
    if (!mounted) return;
    setState(() => _leaving = false);
    final message = switch (result) {
      LeadWithdrawOutcome.unsubscribed => 'You are unsubscribed.',
      LeadWithdrawOutcome.nothingToDo => null,
      LeadWithdrawOutcome.useEmailLink =>
        'Use the unsubscribe link in any email we sent you.',
      LeadWithdrawOutcome.offline =>
        'You seem to be offline. Try again when you are connected.',
      LeadWithdrawOutcome.failed =>
        'That did not go through. Try again in a moment.',
    };
    if (message != null) {
      messenger.showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = context.watch<CustomerRepository>();
    final consent = watchOptional<ConsentRepository>(context);
    final accounts =
        watchOptional<AccountController>(context)?.available ?? false;
    // Nothing to unsubscribe from in a build without accounts, unless an
    // earlier email sign-up is still on file.
    final canLeave = repo.hasAccount || accounts || repo.leadSubscribed;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader(
          title: 'Communication preferences',
          icon: Icons.mail_outline_rounded,
        ),
        MghCard(
          child: repo.hasAccount
              ? _switches(context, repo, consent)
              : _guest(context, repo, accounts: accounts),
        ),
        if (canLeave)
          const Padding(
            padding: EdgeInsets.fromLTRB(4, Space.m, 4, 0),
            child: Text(
              'You can unsubscribe any time here or from any message.',
              style: TextStyle(color: BrandColors.muted, fontSize: 13),
            ),
          ),
      ],
    );
  }

  // ---------------------------------------------------------------- signed in --

  Widget _switches(
    BuildContext context,
    CustomerRepository repo,
    ConsentRepository? consent,
  ) {
    final backup = consent?.allows(ConsentKind.cloudBackup) ?? false;
    const email = CommunicationKind.marketingEmail;
    const sms = CommunicationKind.marketingSms;
    const offers = CommunicationKind.personalisedOffers;
    final phone = repo.profile.phone;
    return Column(
      children: [
        _ConsentRow(
          kind: email,
          repo: repo,
          note: _notes[email],
          onChanged: (v) => _set(repo, email, v),
        ),
        const Divider(height: Space.xl + Space.s),
        _ConsentRow(
          kind: sms,
          repo: repo,
          note: _notes[sms],
          enabled: phone != null || repo.consentGranted(sms),
          extras: [
            Text(
              phone == null
                  ? 'Add a mobile number in Your details and save it to turn '
                        'this on.'
                  : 'Number: ${CustomerValidation.displayPhone(phone)}',
              style: const TextStyle(color: BrandColors.muted, fontSize: 13),
            ),
          ],
          onChanged: (v) => _set(repo, sms, v),
        ),
        const Divider(height: Space.xl + Space.s),
        _ConsentRow(
          kind: offers,
          repo: repo,
          note: _notes[offers],
          extras: [
            InfoNote(
              text: backup
                  ? 'This works while "Back up to my account" is on. It is '
                        'on now.'
                  : 'This only works while "Back up to my account" is on. It '
                        'is off now, so it has no effect yet. Backup also '
                        'keeps your garage, reports and profile details in '
                        'your account.',
            ),
            if (!backup && consent != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => consent.set(ConsentKind.cloudBackup, true),
                  style: TextButton.styleFrom(
                    foregroundColor: BrandColors.lightGrey,
                    minimumSize: const Size(44, 44),
                    padding: const EdgeInsets.symmetric(horizontal: Space.s),
                  ),
                  child: const Text('Turn on backup too'),
                ),
              ),
            _WhatThisMeans(
              expanded: _explainOffers,
              onToggle: () => setState(() => _explainOffers = !_explainOffers),
            ),
          ],
          onChanged: (v) => _set(repo, offers, v),
        ),
      ],
    );
  }

  // -------------------------------------------------------------------- guest --

  Widget _guest(
    BuildContext context,
    CustomerRepository repo, {
    required bool accounts,
  }) {
    final lead = readOptional<LeadService>(context);
    final signedUpAt = repo.leadSubscribedAt;
    final sentTo = signedUpAt == null
        ? 'Sent to ${repo.leadEmail}.'
        : 'Sent to ${repo.leadEmail}. You signed up on '
              '${_day.format(signedUpAt)}.';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (repo.leadSubscribed) ...[
          const Text(
            'Tips and new product news',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: Space.xs),
          Text(
            sentTo,
            style: const TextStyle(
              color: BrandColors.muted,
              fontSize: 13,
              height: 1.45,
            ),
          ),
          const SizedBox(height: Space.s),
          if (repo.leadUnsubscribePending)
            const Text(
              'Your request to unsubscribe will finish when you are online.',
              style: TextStyle(color: BrandColors.muted, fontSize: 13),
            )
          else if (lead != null)
            TextButton(
              onPressed: _leaving ? null : () => _unsubscribe(lead),
              style: TextButton.styleFrom(
                foregroundColor: BrandColors.lightGrey,
                minimumSize: const Size(44, 44),
                padding: EdgeInsets.zero,
              ),
              child: const Text('Unsubscribe'),
            ),
          if (accounts) const Divider(height: Space.xl + Space.s),
        ],
        // Email, text and offer choices need an account. Without accounts in
        // this build they cannot be turned on, so they are not offered.
        if (accounts) ...[
          const Text(
            'Email and text messages',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: Space.xs),
          const Text(
            'These choices are kept with an account, so we can honour them '
            'and you can change them any time.',
            style: TextStyle(
              color: BrandColors.muted,
              fontSize: 13,
              height: 1.45,
            ),
          ),
          const SizedBox(height: Space.s),
          TextButton(
            onPressed: () => AuthScreen.open(context),
            style: TextButton.styleFrom(
              minimumSize: const Size(44, 44),
              padding: EdgeInsets.zero,
            ),
            child: const Text('Create an account'),
          ),
        ] else if (!repo.leadSubscribed)
          Text(
            'Email and text updates are not offered in this version of the '
            'app.',
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: BrandColors.muted),
          ),
      ],
    );
  }
}

/// One choice: what it is, the exact words, when you agreed, and the switch.
class _ConsentRow extends StatelessWidget {
  const _ConsentRow({
    required this.kind,
    required this.repo,
    required this.onChanged,
    this.enabled = true,
    this.note,
    this.extras = const [],
  });

  final CommunicationKind kind;
  final CustomerRepository repo;
  final ValueChanged<bool> onChanged;
  final bool enabled;
  final String? note;
  final List<Widget> extras;

  String get _caption {
    final r = repo.consents[kind];
    final version = 'Wording version ${CommunicationConsentCopy.version}';
    if (r.granted && r.at != null) {
      return 'You agreed on ${_day.format(r.at!)} (wording version '
          '${r.textVersion})';
    }
    if (r.isRecorded) return 'Turned off on ${_day.format(r.at!)}';
    return version;
  }

  @override
  Widget build(BuildContext context) {
    // A "yes" given under older wording is still a yes (and is still on at the
    // server), so the switch shows it as on and turning it off withdraws it
    // straight away. Agreeing to the new wording is a separate, optional step.
    final stale = repo.consentStale(kind);
    final on = repo.consentGranted(kind);
    final caption = stale
        ? 'You agreed on ${_day.format(repo.consents[kind].at!)} to older '
              'wording, and this is still on. Our wording has changed since.'
        : _caption;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The title is what a screen reader announces with the switch; the
        // wording and the record of when you agreed are the hint after it.
        MergeSemantics(
          child: Semantics(
            hint: '${CommunicationConsentCopy.textFor(kind)} $caption',
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        CommunicationConsentCopy.titleFor(kind),
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: Space.xs),
                      ExcludeSemantics(
                        child: Text(
                          CommunicationConsentCopy.textFor(kind),
                          style: const TextStyle(
                            color: BrandColors.muted,
                            fontSize: 13,
                            height: 1.45,
                          ),
                        ),
                      ),
                      const SizedBox(height: Space.xs + 2),
                      ExcludeSemantics(
                        child: Text(
                          caption,
                          style: const TextStyle(
                            color: BrandColors.muted,
                            fontSize: 13,
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: Space.m),
                Switch(
                  value: on,
                  onChanged: enabled
                      ? (v) {
                          Haptics.select();
                          onChanged(v);
                        }
                      : null,
                ),
              ],
            ),
          ),
        ),
        if (stale) ...[
          const SizedBox(height: Space.xs),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => onChanged(true),
              style: TextButton.styleFrom(
                foregroundColor: BrandColors.lightGrey,
                minimumSize: const Size(44, 44),
                padding: const EdgeInsets.symmetric(horizontal: Space.s),
              ),
              child: const Text('Agree to the new wording'),
            ),
          ),
        ],
        for (final w in extras) ...[const SizedBox(height: Space.s), w],
        if (note != null) ...[
          const SizedBox(height: Space.s),
          InfoNote(text: note!, color: BrandColors.caution, live: true),
        ],
      ],
    );
  }
}

/// A short, plain list of exactly what "make what I get more relevant" uses.
class _WhatThisMeans extends StatelessWidget {
  const _WhatThisMeans({required this.expanded, required this.onToggle});
  final bool expanded;
  final VoidCallback onToggle;

  static const _used = [
    'Your answers to the questions in About you',
    'Your state and postcode',
    // Added, not "registered": this list is read before backup is on too.
    'The names of the products you have added',
  ];

  @override
  Widget build(BuildContext context) {
    final reduced = Motion.reduced(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          button: true,
          expanded: expanded,
          child: InkWell(
            borderRadius: BorderRadius.circular(AppTheme.radiusControl),
            onTap: () {
              Haptics.tap();
              onToggle();
            },
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'What this means',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: BrandColors.lightGrey,
                    ),
                  ),
                  const SizedBox(width: Space.xs),
                  AnimatedRotation(
                    turns: expanded ? 0.5 : 0,
                    duration: reduced ? Duration.zero : Motion.quick,
                    child: const Icon(
                      Icons.expand_more_rounded,
                      size: 20,
                      color: BrandColors.muted,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        SmoothSize(
          child: expanded
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Only while "Back up to my account" is on, and only if '
                      'you turn this on, these can be used to choose which '
                      'tips and offers we send you:',
                      style: TextStyle(
                        color: BrandColors.muted,
                        fontSize: 13,
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: Space.s),
                    for (final item in _used)
                      Padding(
                        padding: const EdgeInsets.only(bottom: Space.xs),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              '•  ',
                              style: TextStyle(color: BrandColors.muted),
                            ),
                            Expanded(
                              child: Text(
                                item,
                                style: const TextStyle(
                                  color: BrandColors.lightGrey,
                                  fontSize: 13,
                                  height: 1.45,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: Space.xs),
                    const Text(
                      'None of your VIN, vehicle details or scanner readings '
                      'is used. Turn this off at any time and none of the '
                      'above is used.',
                      style: TextStyle(
                        color: BrandColors.muted,
                        fontSize: 13,
                        height: 1.45,
                      ),
                    ),
                  ],
                )
              : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }
}
