import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/privacy/consent_repository.dart';
import '../../core/theme/app_theme.dart';
import '../widgets/haptics.dart';

/// Plain-language descriptions shared by onboarding and the privacy screen,
/// so what we say is identical everywhere.
///
/// This wording is versioned by `ConsentRepository.policyVersion`: change any
/// text here and bump it (a test pins the text so a silent edit fails). The
/// backup wording shipped in version 1 was: "Keep your garage and reports safe
/// in your account and sync them across your phones. Only you can read them,
/// and VINs are never uploaded."
class ConsentCopy {
  const ConsentCopy._();

  static const analyticsTitle = 'Help improve the app';
  static const analyticsBody =
      'Anonymous usage: which screens are used, whether scanners connect, and '
      'which scanner models work. Never your VIN, name, location or readings.';

  static const contributeTitle = 'Share anonymous fault data';
  static const contributeBody =
      'After a scan on a real car, send the fault codes plus make, model and '
      'year – nothing that identifies you or your car. Demo scans are never '
      'sent. This helps us make better guidance for your model.';

  static const backupTitle = 'Back up to my account';
  static const backupBody =
      'Keep your garage, your reports and your profile details (name, '
      'postcode, products and answers) in your account, and sync them across '
      'your phones. Other people cannot see them, and VINs are never '
      'uploaded. Your phone number is only kept if you choose text messages.';

  /// Every text above, in a fixed order, for fingerprinting.
  static const allText = [
    analyticsTitle,
    analyticsBody,
    contributeTitle,
    contributeBody,
    backupTitle,
    backupBody,
  ];
}

/// Width taken by a consent row's icon and its gap; dividers between rows
/// indent by the same amount so they line up with the text.
const _textInset = 20.0 + Space.l;

/// One consent choice: a small muted icon, a plain title and explanation, and
/// a switch. Flat – it sits on whatever surface the caller provides.
class ConsentSwitch extends StatelessWidget {
  const ConsentSwitch({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String body;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    // A screen reader says the title and the switch; the longer explanation
    // is a hint it reads after a pause, so it is not droned on every visit.
    return MergeSemantics(
      child: Semantics(
        hint: body,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: Space.xs),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(icon, color: BrandColors.muted, size: 20),
              ),
              const SizedBox(width: Space.l),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: Space.xs),
                    ExcludeSemantics(
                      child: Text(
                        body,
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
                value: value,
                onChanged: onChanged == null
                    ? null
                    : (v) {
                        Haptics.select();
                        onChanged!(v);
                      },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The two anonymous-data switches. Everything is off until the user turns it
/// on.
class AnonymousDataSwitches extends StatelessWidget {
  const AnonymousDataSwitches({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.watch<ConsentRepository>();
    return Column(
      children: [
        ConsentSwitch(
          icon: Icons.insights_rounded,
          title: ConsentCopy.analyticsTitle,
          body: ConsentCopy.analyticsBody,
          value: c.allows(ConsentKind.usageAnalytics),
          onChanged: (v) => c.set(ConsentKind.usageAnalytics, v),
        ),
        const Divider(height: Space.xl, indent: _textInset),
        ConsentSwitch(
          icon: Icons.car_repair_rounded,
          title: ConsentCopy.contributeTitle,
          body: ConsentCopy.contributeBody,
          value: c.allows(ConsentKind.diagnosticContributions),
          onChanged: (v) => c.set(ConsentKind.diagnosticContributions, v),
        ),
      ],
    );
  }
}
