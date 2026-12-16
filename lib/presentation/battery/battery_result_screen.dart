import 'package:flutter/material.dart';

import '../../vehicle/battery/battery_test_result.dart';
import '../../vehicle/battery/battery_test_store.dart';
import '../widgets/design_system.dart';
import 'battery_results.dart';

/// A battery test kept on the phone: read it again, share it or delete it.
class BatteryResultScreen extends StatelessWidget {
  const BatteryResultScreen({
    super.key,
    required this.result,
    required this.store,
  });

  final BatteryTestResult result;
  final BatteryTestStore store;

  static Future<void> open(
    BuildContext context,
    BatteryTestResult result,
    BatteryTestStore store,
  ) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => BatteryResultScreen(result: result, store: store),
    ),
  );

  Future<void> _delete(BuildContext context) async {
    final nav = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this result?'),
        content: const Text('It’s removed from this phone.'),
        actions: [
          TextButton(
            style: TextButton.styleFrom(foregroundColor: BrandColors.muted),
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: BrandColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await store.delete(result.id);
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'Couldn’t delete the result just now. It’s still saved; please '
            'try again.',
          ),
        ),
      );
      return;
    }
    nav.pop();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Battery test'),
        actions: [
          IconButton(
            tooltip: 'Delete',
            onPressed: () => _delete(context),
            icon: const Icon(Icons.delete_outline),
          ),
        ],
      ),
      body: SafeArea(bottom: false, child: BatteryResultView(result: result)),
      bottomNavigationBar: PinnedActionBar(
        children: [
          Builder(
            builder: (bctx) => FilledButton.icon(
              onPressed: () => shareBatteryResult(bctx, result),
              icon: const Icon(Icons.ios_share_rounded),
              label: const Text('Share result'),
            ),
          ),
        ],
      ),
    );
  }
}
