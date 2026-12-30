import 'package:flutter/material.dart';

/// Used to interrupt with a "register your scanner" sheet after the first
/// connection. The app no longer interrupts: registration lives in Settings.
/// This only passes [child] through until the home shell stops using it.
class CustomerMoments extends StatelessWidget {
  const CustomerMoments({super.key, required this.child});
  final Widget child;

  static const momentId = 'register_after_first_real_connect';

  @override
  Widget build(BuildContext context) => child;
}
