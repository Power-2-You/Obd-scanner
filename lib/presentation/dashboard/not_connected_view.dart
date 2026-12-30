import 'package:flutter/material.dart';

import '../../device/connection_controller.dart';
import '../connect/connect_screen.dart';
import '../widgets/design_system.dart';

/// The Live data tab before a scanner is connected: the car's OBD2 socket,
/// what live data shows, and the button that connects.
class NotConnectedView extends StatelessWidget {
  const NotConnectedView({super.key, required this.connection});
  final ConnectionController connection;

  @override
  Widget build(BuildContext context) {
    final busy = connection.isBusy;
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: Space.xxl),
        Center(child: ObdPort(width: 180, busy: busy)),
        const SizedBox(height: Space.xl),
        Text(
          busy ? connection.statusLabel : 'Connect your OBD2 scanner',
          textAlign: TextAlign.center,
          style: text.headlineSmall,
        ),
        const SizedBox(height: Space.s),
        Text(
          switch (connection.phase) {
            ConnectionPhase.noVehicle =>
              'The scanner is connected but your car isn’t answering. Turn '
                  'the ignition on.',
            ConnectionPhase.disconnecting =>
              'Closing the connection to the scanner.',
            _ when busy => 'Keep your phone near the scanner.',
            _ =>
              'See engine speed, road speed, temperatures, fuel and battery '
                  'voltage as your car reports them.',
          },
          textAlign: TextAlign.center,
          style: text.bodyLarge,
        ),
        if (connection.phase == ConnectionPhase.failed &&
            connection.error != null) ...[
          const SizedBox(height: Space.l),
          InfoNote(
            live: true,
            icon: Icons.link_off_rounded,
            color: AppColors.caution,
            text: connection.error!.userMessage,
          ),
        ],
        const SizedBox(height: Space.xl),
        FilledButton(
          onPressed: () => ConnectScreen.open(context),
          child: Text(busy ? 'View progress' : 'Connect scanner'),
        ),
      ],
    );
  }
}
