import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../account/account_controller.dart';
import '../../cloud/sync_controller.dart';
import '../../core/config/app_config.dart';
import '../../core/privacy/consent_repository.dart';
import '../../core/theme/app_theme.dart';
import '../../customer/customer_sync.dart';
import '../customer/customer_profile_screen.dart';
import '../customer/customer_widgets.dart';
import '../customer/register_product_screen.dart';
import '../developer/developer_screen.dart';
import '../shop/shop_screen.dart';
import '../widgets/common.dart';
import '../widgets/haptics.dart';
import 'auth_screen.dart';
import 'consent_tiles.dart';
import 'legal_links.dart';
import 'privacy_screen.dart';
import 'settings_list.dart';

/// Settings: account and backup where there is one, the person's details,
/// privacy, help and the shop. Plain rows, nothing to sell.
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
          'reports on this phone are kept. Your details on this phone '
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
            style: TextButton.styleFrom(foregroundColor: AppColors.danger),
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
    final reaches = productsReachUs(context);
    final sharing =
        consent.allows(ConsentKind.usageAnalytics) ||
        consent.allows(ConsentKind.diagnosticContributions);
    const gap = SizedBox(height: Space.l);

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          Space.screen,
          Space.s,
          Space.screen,
          Space.xxl,
        ),
        children: [
          if (available && !signedIn) ...[
            SettingsGroup(
              children: [
                SettingsTile(
                  icon: Icons.cloud_upload_outlined,
                  title: 'Create account',
                  subtitle:
                      'Optional. Backs up your garage and reports, so they '
                      'move with you to a new phone.',
                  onTap: () => _signUp(context),
                ),
                SettingsTile(
                  icon: Icons.login_rounded,
                  title: 'Sign in',
                  onTap: () => AuthScreen.open(context, signUp: false),
                ),
              ],
            ),
            gap,
          ],
          if (available && signedIn) ...[
            _AccountCard(account: account, consent: consent, sync: sync),
            gap,
          ],
          SettingsGroup(
            children: [
              SettingsTile(
                icon: Icons.person_outline_rounded,
                title: 'Your details',
                subtitle: 'Name, contact details and products you own',
                onTap: () => CustomerProfileScreen.open(context),
              ),
              // It is only called registering when it reaches My Garage
              // Hero; otherwise the details are kept on this phone.
              SettingsTile(
                icon: Icons.verified_outlined,
                title: reaches
                    ? 'Register your scanner'
                    : 'Scanner warranty details',
                subtitle: reaches
                    ? 'Keep your purchase details on file for warranty'
                    : 'Keep the serial number and purchase date on this phone',
                onTap: () => RegisterProductScreen.openScanner(context),
              ),
              SettingsTile(
                icon: Icons.lock_outline_rounded,
                title: 'Data & privacy',
                subtitle: sharing
                    ? 'You are sharing anonymous data'
                    : available
                    ? 'Nothing is shared'
                    : 'Everything stays on this phone. Export a copy any '
                          'time.',
                onTap: () => PrivacyScreen.open(context),
              ),
            ],
          ),
          gap,
          SettingsGroup(
            children: [
              // No web address in the titles: at large text sizes it could
              // only break mid-word.
              SettingsTile(
                icon: Icons.help_outline_rounded,
                title: 'Help & support',
                subtitle: 'Opens our contact page in your browser',
                trailing: const Icon(
                  Icons.north_east_rounded,
                  size: 18,
                  color: AppColors.faint,
                ),
                onTap: () => LegalLinks.open(LegalLinks.support),
              ),
              // The one way into the support screen, in every build: what
              // the scanner connection is doing, and a log (personal
              // details removed) that the person can choose to share.
              SettingsTile(
                icon: Icons.receipt_long_outlined,
                title: 'Connection log',
                subtitle: 'For support, if your scanner won’t connect',
                onTap: () => DeveloperScreen.open(context),
              ),
              SettingsTile(
                icon: Icons.storefront_outlined,
                title: 'Shop',
                subtitle: 'Tools and accessories from My Garage Hero',
                onTap: () => ShopScreen.open(context),
              ),
            ],
          ),
          if (available && signedIn) ...[
            gap,
            SettingsGroup(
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
                  color: AppColors.danger,
                  onTap: account.busy ? null : () => _delete(context),
                ),
              ],
            ),
            if (account.error != null) ...[
              const SizedBox(height: Space.m),
              InfoNote(
                text: account.error!,
                icon: Icons.error_outline,
                color: AppColors.danger,
                live: true,
              ),
            ],
          ],
          const SizedBox(height: Space.xl),
          const _Footer(),
        ],
      ),
    );
  }
}

/// Who is signed in, and whether their garage is backed up.
class _AccountCard extends StatelessWidget {
  const _AccountCard({
    required this.account,
    required this.consent,
    required this.sync,
  });
  final AccountController account;
  final ConsentRepository consent;
  final SyncController sync;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final on = consent.allows(ConsentKind.cloudBackup);
    return MghCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Signed in as', style: text.bodySmall),
          Text(
            account.user?.email ?? '',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: text.titleMedium,
          ),
          const Divider(height: Space.xl),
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
      SyncState.syncing => (AppColors.info, 'Backing up…'),
      SyncState.error => (AppColors.caution, sync.error ?? 'Backup paused'),
      _ =>
        sync.lastSyncedAt == null
            ? (AppColors.muted, 'Waiting for first backup')
            : (
                AppColors.success,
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
                style: const TextStyle(color: AppColors.muted, fontSize: 14),
              ),
            ),
          ],
        ),
        TextButton(
          onPressed: sync.state == SyncState.syncing ? null : sync.syncNow,
          style: TextButton.styleFrom(
            foregroundColor: AppColors.body,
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
    final style = Theme.of(context).textTheme.bodySmall;
    return Column(
      children: [
        Text(
          'Made by My Garage Hero',
          textAlign: TextAlign.center,
          style: style,
        ),
        const SizedBox(height: 2),
        Text(
          'Version ${AppConfig.appVersion}',
          textAlign: TextAlign.center,
          style: style,
        ),
      ],
    );
  }
}

/// The settings button in a tab's header, always the last action. The whole
/// 44-point square is the touch target. When someone is signed in, a small
/// dot says so (and so does its label).
class AccountButton extends StatelessWidget {
  const AccountButton({super.key});

  @override
  Widget build(BuildContext context) {
    final signedIn = context.select<AccountController?, bool>(
      (a) => a?.user != null,
    );
    return Semantics(
      // Its own stop for a screen reader, never read as part of the title.
      container: true,
      button: true,
      label: signedIn ? 'Settings, signed in' : 'Settings',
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
            child: Stack(
              alignment: Alignment.center,
              children: [
                const Icon(
                  Icons.settings_outlined,
                  size: 24,
                  color: AppColors.body,
                ),
                if (signedIn)
                  Positioned(
                    top: 9,
                    right: 9,
                    child: Container(
                      width: 8,
                      height: 8,
                      decoration: const BoxDecoration(
                        color: AppColors.success,
                        shape: BoxShape.circle,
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
