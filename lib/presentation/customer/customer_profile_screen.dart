import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/privacy/consent_repository.dart';
import '../widgets/design_system.dart';
import '../../customer/customer_models.dart';
import '../../customer/customer_repository.dart';
import '../../customer/customer_sync.dart';
import '../account/legal_links.dart';
import '../account/privacy_screen.dart';
import 'communication_section.dart';
import 'customer_widgets.dart';
import 'profile_sections.dart';

/// Everything the app knows about you, in one calm place: your details, your
/// products, a few optional questions, and who may contact you. Every field is
/// optional, and everything is kept on this phone unless you turn on account
/// backup.
class CustomerProfileScreen extends StatefulWidget {
  const CustomerProfileScreen({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => const CustomerProfileScreen()));

  @override
  State<CustomerProfileScreen> createState() => _CustomerProfileScreenState();
}

class _CustomerProfileScreenState extends State<CustomerProfileScreen> {
  /// Bumped after "Delete my profile" so the form starts again from blank.
  int _generation = 0;

  Future<void> _delete() async {
    final repo = context.read<CustomerRepository>();
    final messenger = ScaffoldMessenger.of(context);
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete your profile?'),
        content: const Text(
          'This removes your details, products and answers from this phone, '
          'turns off your email and text choices, and removes the copy kept '
          'with your account if you have one. Your vehicles and reports are '
          'not touched.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: BrandColors.danger),
            child: const Text('Delete profile'),
          ),
        ],
      ),
    );
    if (yes != true) return;
    await repo.clearAll();
    if (!mounted) return;
    setState(() => _generation++);
    Haptics.success();
    messenger.showSnackBar(
      const SnackBar(content: Text('Your profile was deleted.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Your profile')),
      body: SafeArea(
        child: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(
            Space.screen,
            Space.s,
            Space.screen,
            Space.xxl,
          ),
          children: [
            const Reveal(child: _Header()),
            const Reveal(
              index: 1,
              offset: Offset(0, 10),
              child: SectionHeader(
                title: 'Your details',
                icon: Icons.person_outline_rounded,
              ),
            ),
            Reveal(
              index: 1,
              offset: const Offset(0, 10),
              child: _DetailsCard(key: ValueKey(_generation)),
            ),
            const Reveal(
              index: 2,
              offset: Offset(0, 10),
              child: ProductsSection(),
            ),
            const Reveal(
              index: 3,
              offset: Offset(0, 10),
              child: AnswersSection(),
            ),
            const Reveal(
              index: 4,
              offset: Offset(0, 10),
              child: CommunicationSection(),
            ),
            const SizedBox(height: Space.xl),
            Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TextButton.icon(
                  onPressed: () => PrivacyScreen.open(context),
                  style: TextButton.styleFrom(
                    foregroundColor: BrandColors.lightGrey,
                    minimumSize: const Size(44, 44),
                  ),
                  icon: const Icon(Icons.shield_outlined, size: 18),
                  label: const Text('Data & privacy'),
                ),
                LegalLink.privacy(),
              ],
            ),
            Center(
              child: TextButton(
                onPressed: _delete,
                style: TextButton.styleFrom(
                  foregroundColor: BrandColors.danger,
                  minimumSize: const Size(44, 44),
                ),
                child: const Text('Delete my profile'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header();

  @override
  Widget build(BuildContext context) {
    final repo = context.watch<CustomerRepository>();
    final percent = repo.completeness;
    final text = Theme.of(context).textTheme;
    return MghCard(
      tone: CardTone.emphasis,
      padding: const EdgeInsets.all(Space.l),
      child: Row(
        children: [
          CompletenessRing(
            percent: percent,
            size: 64,
            child: const MghMark(size: 28),
          ),
          const SizedBox(width: Space.l),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  percent >= 100
                      ? 'Your profile is complete'
                      : '$percent% complete',
                  style: text.titleLarge,
                ),
                const SizedBox(height: 2),
                Text(
                  'Everything here is optional. Share only what you want to.',
                  style: text.bodyMedium?.copyWith(color: BrandColors.muted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ----------------------------------------------------------------- details --

class _DetailsCard extends StatefulWidget {
  const _DetailsCard({super.key});

  @override
  State<_DetailsCard> createState() => _DetailsCardState();
}

class _DetailsCardState extends State<_DetailsCard> {
  /// Focusing a field scrolls it into view with room below it, so the Save
  /// button that follows the last field is not left under the keyboard.
  static const _scrollPast = EdgeInsets.fromLTRB(20, 20, 20, 140);

  final _first = TextEditingController();
  final _last = TextEditingController();
  final _email = TextEditingController();
  final _postcode = TextEditingController();
  final _phone = TextEditingController();

  AuState? _state;
  String _base = '';
  Map<DetailsField, String> _errors = const {};
  bool _saving = false;
  bool _justSaved = false;
  Timer? _flash;

  @override
  void initState() {
    super.initState();
    _seed(context.read<CustomerRepository>());
  }

  @override
  void dispose() {
    _flash?.cancel();
    for (final c in [_first, _last, _email, _postcode, _phone]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Fills the fields from what is stored (also tidies them after a save).
  void _seed(CustomerRepository repo) {
    final p = repo.profile;
    _first.text = p.firstName ?? '';
    _last.text = p.lastName ?? '';
    _email.text = repo.hasAccount ? '' : (p.email ?? '');
    _postcode.text = p.postcode ?? '';
    _phone.text = p.phone == null
        ? ''
        : CustomerValidation.displayPhone(p.phone!);
    _state = p.state;
    _base = _snapshot();
  }

  String _snapshot() => [
    _first.text.trim(),
    _last.text.trim(),
    _email.text.trim(),
    _postcode.text.trim(),
    _phone.text.trim(),
    _state?.code ?? '',
  ].join('\u0001');

  bool get _dirty => _snapshot() != _base;

  void _edited(DetailsField? field) {
    setState(() {
      if (field != null) _errors = {..._errors}..remove(field);
      _justSaved = false;
    });
  }

  Future<bool> _save() async {
    final repo = context.read<CustomerRepository>();
    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    final result = await repo.updateDetails(
      firstName: _first.text,
      lastName: _last.text,
      phone: _phone.text,
      email: repo.hasAccount ? null : _email.text,
      state: _state,
      clearState: _state == null,
      postcode: _postcode.text,
    );
    if (!mounted) return result.saved;
    setState(() {
      _saving = false;
      _errors = result.errors;
      if (result.saved) {
        _seed(repo);
        _justSaved = true;
      }
    });
    if (result.saved) {
      Haptics.success();
      _flash?.cancel();
      _flash = Timer(const Duration(milliseconds: 2400), () {
        if (mounted) setState(() => _justSaved = false);
      });
    } else {
      Haptics.warn();
    }
    return result.saved;
  }

  Future<void> _pickState() async {
    FocusScope.of(context).unfocus();
    final picked = await showModalBottomSheet<_StatePick>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _StateSheet(current: _state),
    );
    if (picked != null && mounted) {
      setState(() {
        _state = picked.state;
        _justSaved = false;
      });
    }
  }

  /// Back with unsaved changes: ask, never lose them quietly.
  Future<void> _leave() async {
    final navigator = Navigator.of(context);
    final choice = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Save your changes?'),
        content: const Text('You edited your details but have not saved them.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Discard'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (choice == null) return;
    if (choice) {
      if (!await _save()) return;
    }
    if (navigator.mounted) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final repo = context.watch<CustomerRepository>();
    final consent = watchOptional<ConsentRepository>(context);
    final sync = watchOptional<CustomerSync>(context);
    final smsOn = repo.consentGranted(CommunicationKind.marketingSms);
    final dirty = _dirty;

    return PopScope(
      canPop: !dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: MghCard(
        child: Column(
          children: [
            TextField(
              controller: _first,
              onTapOutside: dismissKeyboard,
              scrollPadding: _scrollPast,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.givenName],
              maxLength: CustomerValidation.maxName,
              onChanged: (_) => _edited(DetailsField.firstName),
              decoration: optionalField(
                'First name',
                error: _errors[DetailsField.firstName],
              ).copyWith(counterText: ''),
            ),
            const SizedBox(height: Space.m),
            TextField(
              controller: _last,
              onTapOutside: dismissKeyboard,
              scrollPadding: _scrollPast,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.familyName],
              maxLength: CustomerValidation.maxName,
              onChanged: (_) => _edited(DetailsField.lastName),
              decoration: optionalField(
                'Last name',
                error: _errors[DetailsField.lastName],
              ).copyWith(counterText: ''),
            ),
            const SizedBox(height: Space.m),
            if (repo.hasAccount)
              InputDecorator(
                decoration: const InputDecoration(
                  labelText: 'Email',
                  floatingLabelBehavior: FloatingLabelBehavior.always,
                  helperText: 'Your account email.',
                ),
                child: Text(
                  repo.accountEmail ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 16,
                    color: BrandColors.lightGrey,
                  ),
                ),
              )
            else
              TextField(
                controller: _email,
                onTapOutside: dismissKeyboard,
                scrollPadding: _scrollPast,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.email],
                autocorrect: false,
                onChanged: (_) => _edited(DetailsField.email),
                decoration: optionalField(
                  'Email',
                  helper:
                      'Stays on this phone unless you subscribe or back up.',
                  error: _errors[DetailsField.email],
                ),
              ),
            const SizedBox(height: Space.m),
            PickerField(
              label: 'State or territory',
              value: _state?.label,
              onTap: _pickState,
              onClear: () => setState(() {
                _state = null;
                _justSaved = false;
              }),
            ),
            const SizedBox(height: Space.m),
            TextField(
              controller: _postcode,
              onTapOutside: dismissKeyboard,
              scrollPadding: _scrollPast,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.postalCode],
              maxLength: 4,
              onChanged: (_) => _edited(DetailsField.postcode),
              decoration: optionalField(
                'Postcode',
                error: _errors[DetailsField.postcode],
              ).copyWith(counterText: ''),
            ),
            const SizedBox(height: Space.m),
            TextField(
              controller: _phone,
              onTapOutside: dismissKeyboard,
              scrollPadding: _scrollPast,
              enabled: !smsOn,
              keyboardType: TextInputType.phone,
              textInputAction: TextInputAction.done,
              autofillHints: const [AutofillHints.telephoneNumber],
              onChanged: (_) => _edited(DetailsField.phone),
              decoration: optionalField(
                'Mobile number',
                helper: smsOn
                    ? 'Turn off text messages below to change this number.'
                    : 'Only used if you choose text messages below.',
                error: _errors[DetailsField.phone],
              ),
            ),
            const SizedBox(height: Space.l),
            Row(
              children: [
                Expanded(
                  child: Text(
                    storageNote(
                      hasAccount: repo.hasAccount,
                      backupOn:
                          consent?.allows(ConsentKind.cloudBackup) ?? false,
                      syncFailed: sync?.state == CustomerSyncState.error,
                    ),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                const SizedBox(width: Space.m),
                if (_justSaved)
                  Semantics(
                    liveRegion: true,
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.check_rounded,
                          size: 18,
                          color: BrandColors.success,
                        ),
                        SizedBox(width: Space.xs),
                        Text(
                          'Saved',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: BrandColors.success,
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  TextButton(
                    onPressed: dirty && !_saving ? _save : null,
                    style: TextButton.styleFrom(
                      minimumSize: const Size(64, 44),
                    ),
                    child: const Text('Save'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _StatePick {
  const _StatePick(this.state);
  final AuState? state;
}

class _StateSheet extends StatelessWidget {
  const _StateSheet({required this.current});
  final AuState? current;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        Space.screen,
        Space.xs,
        Space.screen,
        Space.xl,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              'State or territory',
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          const SizedBox(height: Space.m),
          SheetOptionRow(
            label: 'Not set',
            selected: current == null,
            onTap: () => Navigator.of(context).pop(const _StatePick(null)),
          ),
          for (final s in AuState.values)
            SheetOptionRow(
              label: s.label,
              selected: current == s,
              onTap: () => Navigator.of(context).pop(_StatePick(s)),
            ),
        ],
      ),
    );
  }
}
