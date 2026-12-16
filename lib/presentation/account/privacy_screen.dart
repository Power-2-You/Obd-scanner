import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/app_services.dart';
import '../../core/config/app_config.dart';
import '../../core/privacy/consent_repository.dart';
import '../../core/theme/app_theme.dart';
import '../../history/history_repository.dart';
import '../../vehicle/vehicle_repository.dart';
import '../motion/reveal.dart';
import '../widgets/common.dart';
import '../widgets/haptics.dart';
import 'consent_tiles.dart';
import 'data_export.dart';
import 'legal_links.dart';
import 'settings_list.dart';

/// One plain statement about what the app does with the person's data.
typedef PrivacyFact = ({IconData icon, String title, String body});

class PrivacyScreen extends StatefulWidget {
  const PrivacyScreen({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => const PrivacyScreen()));

  /// Everything the app holds about the person, readable: what is on this
  /// phone (vehicles, service history, battery test results, reports, and
  /// the profile with its consent history and any email sign-up), what the
  /// account holds, and their sharing choices. No passwords, tokens or ids
  /// are included.
  @visibleForTesting
  static Future<Map<String, Object?>> buildExport(AppServices s) async {
    final cloud = s.account.signedIn
        ? await s.cloud.exportMine().catchError((_) => <String, Object?>{})
        : <String, Object?>{};
    return {
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'app': 'My Garage Hero IQ ${AppConfig.appVersion}',
      'account': s.account.user?.email,
      'onThisPhone': {
        'vehicles': [for (final v in s.vehicles.vehicles) v.toJson()],
        'serviceHistory': s.care.exportJson(),
        'batteryTests': [for (final r in s.batteryTests.all) r.toJson()],
        'reports': [for (final r in s.history.reports) r.toJson()],
        'customer': s.customer.exportJson(),
      },
      'inYourAccount': cloud,
      'sharing': {
        for (final k in ConsentKind.values) k.name: s.consent.allows(k),
      },
    };
  }

  /// What leaves the phone, for this build: the backup and anonymous-data
  /// switches exist only with a backend, and the AI mechanic only with its
  /// proxy. The built-in mechanic guide never sends anything.
  @visibleForTesting
  static String introFor({required bool cloud, required bool ai}) => [
    'Your garage, VINs, service history, battery test results, reports and '
        'profile live on this phone.',
    cloud
        ? 'Anonymous data and account backup are sent only if you switch them '
              'on below, and you can switch them off any time.'
        : 'The app doesn’t collect analytics or upload anything you add.',
    // As onboarding and the AI mechanic's own notice say it.
    if (ai)
      'When you ask the AI mechanic, your question and the chat so far are '
          'sent to an AI service with your car’s make, model, year and '
          'engine, its fault codes and readings – never your VIN, name or '
          'email.',
  ].join(' ');

  /// The rest of what the app does with data, for this build, so this page
  /// is a complete summary on its own. The AI mechanic is covered by
  /// [introFor], and the anonymous-data and backup switches by their own
  /// wording above.
  @visibleForTesting
  static List<PrivacyFact> summaryFor({required bool cloud}) => [
    (
      icon: Icons.bluetooth_rounded,
      title: 'Your car and scanner',
      body:
          'The app connects to your scanner over Bluetooth, or Wi-Fi if you '
          'choose, and only reads from your car. It never clears codes or '
          'changes anything in it.',
    ),
    (
      icon: Icons.storefront_outlined,
      title: 'The Shop',
      // No web address: at 200% text it could only break mid-word.
      body:
          'Products and prices load from the My Garage Hero website, and no '
          'personal information is sent. You buy on the website, in your '
          'browser, where its own privacy policy applies. The app never sees '
          'your payment information.',
    ),
    (
      icon: Icons.receipt_long_outlined,
      title: 'Scanner diagnostics',
      body:
          'While the app is open it keeps a log of the scanner connection, '
          'with personal information removed. It leaves your phone only if '
          'you share it from Account › Scanner diagnostics.',
    ),
    if (cloud) ...[
      (
        icon: Icons.person_outline_rounded,
        title: 'Your account',
        body:
            'An account is optional. It holds your email address and your '
            'email and text choices. With backup on, it also keeps your '
            'garage, reports and profile – never VINs.',
      ),
      (
        icon: Icons.mail_outline_rounded,
        title: 'Emails and texts',
        body:
            'Only if you agree: your email address, first name and, for '
            'texts, mobile number go to Klaviyo, the service we use to send '
            'them. Personalised offers (with backup on) also use your state, '
            'postcode, products and answers. Unsubscribe from any email, or '
            'reply STOP to a text.',
      ),
    ],
    (
      icon: Icons.delete_outline_rounded,
      title: 'Removing your data',
      body: [
        'Delete vehicles, reports and your profile in the app whenever you '
            'like – removing a vehicle removes its service history and '
            'battery tests too. Deleting the app removes everything on this '
            'phone.',
        if (cloud)
          'Deleting your account, on the Account screen, removes everything '
              'backed up to it.',
      ].join(' '),
    ),
  ];

  /// "On this phone: 1 vehicle, 3 service records, 1 battery test result,
  /// 2 reports."
  @visibleForTesting
  static String onThisPhone({
    required int vehicles,
    required int services,
    required int batteryTests,
    required int reports,
  }) {
    String n(int count, String one, String many) =>
        '$count ${count == 1 ? one : many}';
    return 'On this phone: ${n(vehicles, 'vehicle', 'vehicles')}, '
        '${n(services, 'service record', 'service records')}, '
        '${n(batteryTests, 'battery test result', 'battery test results')}, '
        '${n(reports, 'report', 'reports')}.';
  }

  @override
  State<PrivacyScreen> createState() => _PrivacyScreenState();
}

class _PrivacyScreenState extends State<PrivacyScreen> {
  /// An export is being built or the share sheet is open: further taps are
  /// ignored, so one tap is one file.
  bool _exporting = false;

  /// Shares everything as a JSON file. Says so if that did not work, instead
  /// of leaving the person with nothing.
  Future<void> _export(BuildContext tile) async {
    if (_exporting) return;
    setState(() => _exporting = true);
    final s = context.read<AppServices>();
    final messenger = ScaffoldMessenger.of(context);
    final box = tile.findRenderObject() as RenderBox?;
    final origin = box == null || !box.hasSize
        ? null
        : box.localToGlobal(Offset.zero) & box.size;
    try {
      await DataExport.share(
        await PrivacyScreen.buildExport(s),
        origin: origin,
      );
    } catch (_) {
      Haptics.warn();
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not export your data. Try again.')),
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _withdraw(BuildContext context) async {
    final consent = context.read<ConsentRepository>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Stop all sharing?'),
        content: const Text(
          'This turns off analytics, fault-data sharing and cloud backup, and '
          'resets your anonymous ID so future activity cannot be linked to '
          'the past. Data you already contributed is anonymous, so it cannot '
          'be looked up or removed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Stop sharing'),
          ),
        ],
      ),
    );
    if (ok == true) await consent.revokeAll();
  }

  @override
  Widget build(BuildContext context) {
    final consent = context.watch<ConsentRepository>();
    final s = context.read<AppServices>();
    final cloud = s.cloud.isAvailable;
    return Scaffold(
      appBar: AppBar(title: const Text('Data & privacy')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          Space.screen,
          Space.s,
          Space.screen,
          Space.xxl,
        ),
        children: [
          Reveal(
            index: 0,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                PrivacyScreen.introFor(cloud: cloud, ai: s.ai.isConfigured),
                style: Theme.of(context).textTheme.bodyLarge
                    ?.copyWith(color: BrandColors.lightGrey, height: 1.5),
              ),
            ),
          ),
          SectionTitle(cloud ? 'Anonymous data' : 'Sharing'),
          Reveal(
            index: 1,
            child: MghCard(
              child: cloud
                  ? const AnonymousDataSwitches()
                  : const _NothingShared(),
            ),
          ),
          if (cloud) ...[
            const SizedBox(height: Space.s),
            Reveal(index: 2, child: const _ExampleRecord()),
            const SectionTitle('Account backup'),
            Reveal(
              index: 3,
              child: MghCard(
                child: ConsentSwitch(
                  icon: Icons.cloud_done_outlined,
                  title: ConsentCopy.backupTitle,
                  body: s.account.signedIn
                      ? ConsentCopy.backupBody
                      : 'Sign in from the Account screen to use backup.',
                  value: consent.allows(ConsentKind.cloudBackup),
                  onChanged: s.account.signedIn
                      ? (v) => consent.set(ConsentKind.cloudBackup, v)
                      : null,
                ),
              ),
            ),
          ],
          const SectionTitle('Your data'),
          Reveal(
            index: 4,
            child: SettingsGroup(
              children: [
                Builder(
                  builder: (tile) => SettingsTile(
                    icon: Icons.ios_share_rounded,
                    title: 'Export my data',
                    subtitle:
                        'Vehicles, service history, battery tests, reports, '
                        'profile and sharing choices as a JSON file',
                    trailing: _exporting
                        ? const SizedBox.square(
                            dimension: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              semanticsLabel: 'Exporting',
                            ),
                          )
                        : null,
                    onTap: () => _export(tile),
                  ),
                ),
                if (cloud)
                  SettingsTile(
                    icon: Icons.block_rounded,
                    title: 'Stop all sharing',
                    subtitle: 'Turn everything off and reset your anonymous ID',
                    onTap: () => _withdraw(context),
                  ),
              ],
            ),
          ),
          Consumer2<VehicleRepository, HistoryRepository>(
            builder: (_, v, h, _) => ListenableBuilder(
              listenable: Listenable.merge([s.care, s.batteryTests]),
              builder: (_, _) => Padding(
                padding: const EdgeInsets.fromLTRB(4, Space.m, 4, 0),
                child: Text(
                  PrivacyScreen.onThisPhone(
                    vehicles: v.vehicles.length,
                    services: s.care.recordCount,
                    batteryTests: s.batteryTests.all.length,
                    reports: h.reports.length,
                  ),
                  style: const TextStyle(
                    color: BrandColors.muted,
                    fontSize: 13,
                  ),
                ),
              ),
            ),
          ),
          // The whole picture, in plain words, just above the full policy:
          // the switches and the export stay at the top, where people come
          // for them.
          const SectionTitle('How the app uses your data'),
          Reveal(
            index: 5,
            child: MghCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, f) in PrivacyScreen.summaryFor(
                    cloud: cloud,
                  ).indexed) ...[
                    if (i > 0) const SizedBox(height: Space.l),
                    FactRow(icon: f.icon, title: f.title, body: f.body),
                  ],
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: Space.s),
            child: Wrap(
              spacing: Space.s,
              children: [
                LegalLink.privacy(),
                LegalLink(label: 'Contact us', uri: LegalLinks.support),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// In a build without a backend there is nothing to switch on: say so plainly.
class _NothingShared extends StatelessWidget {
  const _NothingShared();

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return MergeSemantics(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 2),
            child: Icon(
              Icons.verified_user_outlined,
              size: 20,
              color: BrandColors.muted,
            ),
          ),
          const SizedBox(width: Space.l),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Nothing is shared', style: t.titleMedium),
                const SizedBox(height: Space.xs),
                Text(
                  'There’s no analytics, no fault-data sharing and no cloud '
                  'backup – what you add stays on this phone.',
                  style: t.bodySmall?.copyWith(height: 1.4),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Shows a real example payload so the consent is informed, not abstract.
class _ExampleRecord extends StatelessWidget {
  const _ExampleRecord();

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppServices>();
    final live = s.contributor.buildRow();
    final example = const JsonEncoder.withIndent('  ').convert(
      live ??
          {
            'make': 'Toyota',
            'model': 'HiLux',
            'year': 2019,
            'stored_codes': ['P0301'],
            'pending_codes': [],
            'mil_on': true,
            'scanner_profile': 'Generic ELM327 BLE',
            'protocol': 'ISO 15765-4 CAN (11/500)',
          },
    );
    return MghCard(
      padding: EdgeInsets.zero,
      child: ExpansionTile(
        shape: const Border(),
        collapsedShape: const Border(),
        iconColor: BrandColors.muted,
        collapsedIconColor: BrandColors.muted,
        tilePadding: const EdgeInsets.symmetric(horizontal: Space.screen),
        title: const Text(
          'See an example fault-data record',
          style: TextStyle(fontWeight: FontWeight.w500, fontSize: 16),
        ),
        subtitle: Text(
          live == null ? 'Example' : 'From your latest scan',
          style: const TextStyle(color: BrandColors.muted, fontSize: 13),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(
          Space.screen,
          0,
          Space.screen,
          Space.screen,
        ),
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(Space.l),
            decoration: BoxDecoration(
              color: BrandColors.surfaceRaised,
              borderRadius: BorderRadius.circular(AppTheme.radiusControl),
            ),
            child: SelectableText(
              example,
              style: const TextStyle(
                fontFamily: 'Menlo',
                fontSize: 12,
                color: BrandColors.lightGrey,
              ),
            ),
          ),
          const SizedBox(height: Space.m),
          const InfoNote(
            text:
                'No VIN, no account, no device ID, no location, no live '
                'readings and nothing from the demo scanner.',
          ),
        ],
      ),
    );
  }
}
