import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../account/account_controller.dart';
import '../../cloud/sync_controller.dart';
import '../../core/config/app_config.dart';
import '../../core/privacy/consent_repository.dart';
import '../../core/theme/app_theme.dart';
import '../../customer/customer_sync.dart';
import '../../shop/shop_controller.dart';
import '../customer/customer_profile_screen.dart';
import '../customer/customer_widgets.dart';
import '../customer/profile_nudge.dart';
import '../developer/developer_screen.dart';
import '../motion/reveal.dart';
import '../widgets/brand.dart';
import '../widgets/common.dart';
import '../widgets/haptics.dart';
import 'auth_screen.dart';
import 'consent_tiles.dart';
import 'legal_links.dart';
import 'privacy_screen.dart';
import 'settings_list.dart';

/// Profile hub: account, backup, privacy, help.
class AccountScreen extends StatelessWidget {
  const AccountScreen({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => const AccountScreen()));

  Future<void> _signUp(BuildContext context) async {
    final ok = await AuthScreen.open(context);
    if (!ok || !context.mounted) return;
    // Offer backup right after sign-in – but never switch it on silently.
    final consent = context.read<ConsentRepository>();
    if (!consent.allows(ConsentKind.cloudBackup)) {
      final yes = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Back up your garage?'),
          content: const Text(
            '${ConsentCopy.backupBody}\n\nYou can change this any time in '
            'Data & privacy.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Not now'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(110, 44)),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Turn on backup'),
            ),
          ],
        ),
      );
      if (yes == true) await consent.set(ConsentKind.cloudBackup, true);
    }
  }

  /// Signs out. If a choice about marketing messages has not reached us yet
  /// (the phone is offline, say), says so first: it will be sent the next time
  /// this account signs in, and nothing is lost.
  Future<void> _signOut(BuildContext context) async {
    final account = context.read<AccountController>();
    final sync = readOptional<CustomerSync>(context);
    if (sync != null && sync.hasPendingWork) {
      final sent = await sync.flushBeforeLeaving();
      if (!sent) {
        if (!context.mounted) return;
        final leave = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Your choices have not been sent'),
            content: const Text(
              'Your email and text choices have not reached us yet – you may '
              'be offline. If you sign out now they are sent the next time you '
              'sign in to this account. Until then, use the unsubscribe link '
              'in any email, or reply STOP to a text.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Stay signed in'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Sign out anyway'),
              ),
            ],
          ),
        );
        if (leave != true) return;
      }
    }
    await account.signOut();
  }

  Future<void> _delete(BuildContext context) async {
    final account = context.read<AccountController>();
    final consent = context.read<ConsentRepository>();
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete your account?'),
        content: const Text(
          'This permanently deletes your account and everything backed up to '
          'it, and turns off any marketing emails and texts. Vehicles and '
          'reports on this phone are kept. Your profile details on this phone '
          'are cleared.\n\n'
          'This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: BrandColors.danger),
            child: const Text('Delete account'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    // The server removes everything backed up to the account as part of
    // deleting it, and deletes nothing at all if it cannot stop marketing. So
    // there is no separate "delete the backup first" step that could leave a
    // signed-in person with their backup gone but their account still there.
    final done = await account.deleteAccount();
    if (done) {
      await consent.set(ConsentKind.cloudBackup, false);
      Haptics.success();
      messenger.showSnackBar(const SnackBar(content: Text('Account deleted.')));
    } else {
      Haptics.warn();
    }
  }

  @override
  Widget build(BuildContext context) {
    final account = context.watch<AccountController>();
    final consent = context.watch<ConsentRepository>();
    final sync = context.watch<SyncController>();
    final available = account.available;
    final signedIn = account.signedIn;
    final signUpIsPrimary = available && !signedIn;
    final sharing =
        consent.allows(ConsentKind.usageAnalytics) ||
        consent.allows(ConsentKind.diagnosticContributions);

    return Scaffold(
      appBar: AppBar(title: const Text('Account')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          Space.screen,
          Space.s,
          Space.screen,
          Space.xxl,
        ),
        children: [
          Reveal(index: 0, child: _Header(account: account)),
          const SizedBox(height: Space.xl),
          // Without a backend, how to keep and remove the data follows the
          // header directly, so it reads as one story.
          if (!available) ...[
            Reveal(index: 1, child: const _OnThisPhoneCard()),
            const SizedBox(height: Space.l),
          ],
          // The sign-up card is this page's one gold action, so the nudge (a
          // second ask) waits until it has gone.
          if (!signUpIsPrimary) ...[
            const ProfileNudgeCard(),
            const SizedBox(height: Space.l),
          ],
          if (available) ...[
            if (!signedIn)
              Reveal(
                index: 1,
                child: _SignUpCard(
                  onCreate: () => _signUp(context),
                  onSignIn: () async {
                    await AuthScreen.open(context, signUp: false);
                  },
                ),
              )
            else
              Reveal(
                index: 1,
                child: _BackupCard(consent: consent, sync: sync),
              ),
            const SizedBox(height: Space.l),
          ],
          Reveal(
            index: 2,
            child: SettingsGroup(
              children: [
                SettingsTile(
                  icon: Icons.badge_outlined,
                  title: 'Your profile',
                  subtitle: 'Name, products you own, preferences',
                  onTap: () => CustomerProfileScreen.open(context),
                ),
                SettingsTile(
                  icon: Icons.shield_outlined,
                  title: 'Data & privacy',
                  subtitle: sharing
                      ? 'You are sharing anonymous data'
                      : 'Nothing is shared',
                  onTap: () => PrivacyScreen.open(context),
                ),
              ],
            ),
          ),
          const SizedBox(height: Space.l),
          Reveal(
            index: 3,
            child: SettingsGroup(
              children: [
                // No web address in the titles: at large text sizes it could
                // only break mid-word.
                SettingsTile(
                  icon: Icons.support_agent_outlined,
                  title: 'Help & support',
                  subtitle: 'Opens our contact page in your browser',
                  trailing: const Icon(
                    Icons.north_east_rounded,
                    size: 18,
                    color: BrandColors.faint,
                  ),
                  onTap: () => LegalLinks.open(LegalLinks.support),
                ),
                // The one way into the support screen, in every build: what
                // the scanner connection is doing, and a log (personal
                // details removed) that the person can choose to share.
                SettingsTile(
                  icon: Icons.tune_rounded,
                  title: 'Scanner diagnostics',
                  subtitle:
                      'Connection status, and a log you can choose '
                      'to share',
                  onTap: () => DeveloperScreen.open(context),
                ),
                SettingsTile(
                  icon: Icons.storefront_outlined,
                  title: 'Shop My Garage Hero',
                  subtitle: 'Opens our website in your browser',
                  trailing: const Icon(
                    Icons.north_east_rounded,
                    size: 18,
                    color: BrandColors.faint,
                  ),
                  onTap: () => context.read<ShopController>().openStore(),
                ),
              ],
            ),
          ),
          if (available && signedIn) ...[
            const SizedBox(height: Space.l),
            Reveal(
              index: 4,
              child: SettingsGroup(
                children: [
                  SettingsTile(
                    icon: Icons.logout_rounded,
                    title: 'Sign out',
                    subtitle: 'Your data stays on this phone',
                    onTap: account.busy ? null : () => _signOut(context),
                  ),
                  SettingsTile(
                    icon: Icons.delete_outline_rounded,
                    title: 'Delete account',
                    color: BrandColors.danger,
                    onTap: account.busy ? null : () => _delete(context),
                  ),
                ],
              ),
            ),
            if (account.error != null) ...[
              const SizedBox(height: Space.m),
              InfoNote(
                text: account.error!,
                icon: Icons.error_outline,
                color: BrandColors.danger,
                live: true,
              ),
            ],
          ],
          const SizedBox(height: Space.xxl),
          const _Footer(),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.account});
  final AccountController account;

  @override
  Widget build(BuildContext context) {
    final user = account.user;
    // Without a backend there is no account to be a guest of: say where the
    // data lives instead.
    final (title, subtitle) = !account.available
        ? (
            'Your data stays on this phone',
            'Your garage, reports and profile are kept only here, and '
                'nothing is uploaded.',
          )
        : user == null
        ? ('Guest', 'Using the app on this phone only')
        : (user.email, 'Signed in');
    return Column(
      children: [
        const SizedBox(height: Space.s),
        Container(
          width: 88,
          height: 88,
          decoration: BoxDecoration(
            color: user == null
                ? BrandColors.surfaceRaised
                : BrandColors.yellow,
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: user == null
              ? const MghMark(size: 46, tone: LogoTone.white)
              : Text(
                  user.initial,
                  style: const TextStyle(
                    fontSize: 38,
                    fontWeight: FontWeight.w700,
                    color: BrandColors.charcoal,
                  ),
                ),
        ),
        const SizedBox(height: Space.l),
        Text(
          title,
          // An email address stays on one line; a sentence wraps.
          maxLines: user == null ? null : 1,
          overflow: user == null ? null : TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: Space.xs),
        Text(
          subtitle,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: BrandColors.muted),
        ),
      ],
    );
  }
}

/// Shown when the app has no cloud backend: everything is on the phone, so
/// say how to keep a copy and how to remove it.
class _OnThisPhoneCard extends StatelessWidget {
  const _OnThisPhoneCard();

  @override
  Widget build(BuildContext context) {
    return MghCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const FactRow(
            icon: Icons.ios_share_rounded,
            title: 'Keep a copy',
            body:
                'Export your vehicles, reports and profile as a file from '
                'Data & privacy.',
          ),
          const SizedBox(height: Space.l),
          const FactRow(
            icon: Icons.delete_outline_rounded,
            title: 'Remove it any time',
            body:
                'Delete a vehicle, a report or your profile whenever you '
                'like. Deleting the app removes everything.',
          ),
          if (AppConfig.aiConfigured) ...[
            const SizedBox(height: Space.l),
            const FactRow(
              icon: Icons.auto_awesome_outlined,
              title: 'Questions to the AI mechanic',
              body:
                  'Only when you ask, your question and scan go to an AI '
                  'service to write the answer – never your VIN, name or '
                  'email.',
            ),
          ],
        ],
      ),
    );
  }
}

class _SignUpCard extends StatelessWidget {
  const _SignUpCard({required this.onCreate, required this.onSignIn});
  final VoidCallback onCreate;
  final VoidCallback onSignIn;

  @override
  Widget build(BuildContext context) {
    const perks = [
      (Icons.cloud_upload_outlined, 'Back up your garage and reports'),
      (Icons.phone_iphone_rounded, 'Pick up where you left off on a new phone'),
      (Icons.history_rounded, 'Keep your diagnostic history'),
    ];
    return MghCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Keep your garage safe',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: Space.xs),
          const Text(
            'An account is optional – the app works fully without one.',
            style: TextStyle(color: BrandColors.muted, fontSize: 14),
          ),
          const SizedBox(height: Space.l),
          for (final (icon, text) in perks)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Icon(icon, size: 20, color: BrandColors.muted),
                  ),
                  const SizedBox(width: Space.m),
                  Expanded(child: Text(text)),
                ],
              ),
            ),
          const SizedBox(height: Space.l),
          FilledButton(
            onPressed: onCreate,
            child: const Text('Create account'),
          ),
          const SizedBox(height: Space.xs),
          Center(
            child: TextButton(
              onPressed: onSignIn,
              style: TextButton.styleFrom(
                foregroundColor: BrandColors.muted,
                minimumSize: const Size(44, 44),
              ),
              child: const Text('I already have an account'),
            ),
          ),
        ],
      ),
    );
  }
}

class _BackupCard extends StatelessWidget {
  const _BackupCard({required this.consent, required this.sync});
  final ConsentRepository consent;
  final SyncController sync;

  @override
  Widget build(BuildContext context) {
    final on = consent.allows(ConsentKind.cloudBackup);
    return MghCard(
      child: Column(
        children: [
          ConsentSwitch(
            icon: Icons.cloud_done_outlined,
            title: ConsentCopy.backupTitle,
            body: ConsentCopy.backupBody,
            value: on,
            onChanged: (v) => consent.set(ConsentKind.cloudBackup, v),
          ),
          if (on) ...[const Divider(height: Space.xl), _SyncRow(sync: sync)],
        ],
      ),
    );
  }
}

class _SyncRow extends StatelessWidget {
  const _SyncRow({required this.sync});
  final SyncController sync;

  @override
  Widget build(BuildContext context) {
    final (color, label) = switch (sync.state) {
      SyncState.syncing => (BrandColors.info, 'Backing up…'),
      SyncState.error => (BrandColors.caution, sync.error ?? 'Backup paused'),
      _ =>
        sync.lastSyncedAt == null
            ? (BrandColors.muted, 'Waiting for first backup')
            : (
                BrandColors.success,
                'Backed up ${DateFormat('d MMM, h:mm\u00a0a').format(sync.lastSyncedAt!)}',
              ),
    };
    // A long status wraps onto its own line and pushes the button below it,
    // so nothing is squeezed at large text sizes.
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: Space.m),
            Flexible(
              child: Text(
                label,
                style: const TextStyle(color: BrandColors.muted, fontSize: 14),
              ),
            ),
          ],
        ),
        TextButton(
          onPressed: sync.state == SyncState.syncing ? null : sync.syncNow,
          style: TextButton.styleFrom(
            foregroundColor: BrandColors.lightGrey,
            minimumSize: const Size(44, 44),
          ),
          child: const Text('Back up now'),
        ),
      ],
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const ExcludeSemantics(
          child: Opacity(opacity: 0.4, child: MghWordmark(height: 11)),
        ),
        const SizedBox(height: Space.s),
        Text(
          'Version ${AppConfig.appVersion}',
          style: const TextStyle(color: BrandColors.muted, fontSize: 12.5),
        ),
      ],
    );
  }
}

/// Avatar button for screen headers – the last action on every tab. The
/// whole 44 pt square is the touch target, not just the 36 pt circle drawn
/// inside it. Without an account controller above it (a screen shown on its
/// own) it shows the signed-out avatar.
class AccountButton extends StatelessWidget {
  const AccountButton({super.key});

  @override
  Widget build(BuildContext context) {
    final initial = context.select<AccountController?, String?>(
      (a) => a?.user?.initial,
    );
    return Semantics(
      button: true,
      label: initial == null ? 'Account' : 'Account, signed in',
      onTap: () => AccountScreen.open(context),
      excludeSemantics: true,
      child: SizedBox.square(
        dimension: 44,
        child: Material(
          type: MaterialType.transparency,
          child: InkResponse(
            onTap: () {
              Haptics.tap();
              AccountScreen.open(context);
            },
            customBorder: const CircleBorder(),
            child: Center(
              child: Ink(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: initial == null
                      ? BrandColors.surfaceRaised
                      : BrandColors.yellow,
                  shape: BoxShape.circle,
                ),
                child: Center(
                  child: initial == null
                      ? const Icon(
                          Icons.person_outline_rounded,
                          size: 20,
                          color: BrandColors.muted,
                        )
                      : Text(
                          initial,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            color: BrandColors.charcoal,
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
