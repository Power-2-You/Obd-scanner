import 'dart:async';

import '../cloud/cloud_gateway.dart';
import 'customer_models.dart';
import 'customer_repository.dart';

/// How a sign-up attempt ended.
enum LeadOutcome {
  /// Accepted. The email list uses double opt-in, so the person still has to
  /// confirm from the email we send them.
  subscribed,

  /// This email was already on the list.
  alreadySubscribed,

  /// The email, or the consent, was not acceptable.
  invalid,

  /// Too many attempts from this connection. Try again in a few minutes.
  rateLimited,

  /// No connection (or no backend in this build).
  offline,

  /// The server could not do it. Try again later.
  failed,
}

class LeadResult {
  const LeadResult(this.outcome);
  final LeadOutcome outcome;

  /// The person is on the list (or already was).
  bool get ok =>
      outcome == LeadOutcome.subscribed ||
      outcome == LeadOutcome.alreadySubscribed;
}

/// How taking someone off the list from the app ended.
enum LeadWithdrawOutcome {
  unsubscribed,

  /// There was no email sign-up from this phone.
  nothingToDo,

  /// The app cannot do it for this sign-up; the unsubscribe link in any email
  /// still works.
  useEmailLink,
  offline,
  failed,
}

/// Where sign-ups are sent. A tiny interface so tests can stand in for the
/// network.
abstract interface class LeadRemote {
  bool get isAvailable;
  Future<FunctionResult> send(Map<String, Object?> body);
}

/// Sends sign-ups to the `capture-lead` edge function.
class GatewayLeadRemote implements LeadRemote {
  const GatewayLeadRemote(this.gateway);
  final CloudGateway gateway;

  @override
  bool get isAvailable => gateway.isAvailable;

  @override
  Future<FunctionResult> send(Map<String, Object?> body) =>
      gateway.invokeFunction('capture-lead', body);
}

/// Email sign-up for people WITHOUT an account.
///
/// Nothing is sent unless the caller passes `consent: true`, which the screen
/// must only do after the person ticked an unticked box next to
/// [CommunicationConsentCopy.leadText]. Each request carries the wording
/// version and an empty honeypot field. A successful sign-up is remembered on
/// the phone (see `CustomerRepository.leadSubscribed`) so the card stops
/// asking.
class LeadService {
  LeadService({
    required this.remote,
    required this.customer,
    this.retryDelays = const [
      Duration(seconds: 30),
      Duration(minutes: 5),
      Duration(hours: 1),
    ],
  }) {
    customer.addListener(_onCustomer);
  }

  final LeadRemote remote;
  final CustomerRepository customer;
  final List<Duration> retryDelays;

  Timer? _retry;
  int _attempts = 0;
  bool _busy = false;
  bool _disposed = false;

  /// Resumes an unsubscribe that was waiting (for example after "Stop all
  /// sharing" while offline). Called once at app start.
  void start() => _onCustomer();

  /// Signs [email] up for tips and new-product news.
  ///
  /// [consent] must be true; anything else returns [LeadOutcome.invalid]
  /// without contacting the server. [source] says where it happened
  /// (`shop`, `garage` …).
  Future<LeadResult> subscribe(
    String email, {
    String? firstName,
    String source = 'app',
    bool consent = false,
  }) async {
    final address = email.trim();
    if (!consent || !CustomerValidation.email(address)) {
      return const LeadResult(LeadOutcome.invalid);
    }
    if (customer.leadSubscribed &&
        customer.leadEmail?.toLowerCase() == address.toLowerCase()) {
      return const LeadResult(LeadOutcome.alreadySubscribed);
    }
    if (!remote.isAvailable) return const LeadResult(LeadOutcome.offline);

    final name = firstName == null ? null : CustomerValidation.name(firstName);
    final res = await remote.send({
      'email': address,
      'first_name': ?name,
      'source': source,
      'consent': true,
      'consent_text_version': CommunicationConsentCopy.version,
      // Honeypot: real people never see this field, so it is always empty.
      'website': '',
    });

    if (res.status == 0) return const LeadResult(LeadOutcome.offline);
    if (res.status == 429) return const LeadResult(LeadOutcome.rateLimited);
    if (res.status == 400 || res.status == 422) {
      return const LeadResult(LeadOutcome.invalid);
    }
    if (!res.ok) return const LeadResult(LeadOutcome.failed);

    final already = res.body['status'] == 'already_subscribed';
    final sameAsBefore =
        customer.leadEmail?.toLowerCase() == address.toLowerCase();
    await customer.recordLeadSubscribed(
      email: address,
      source: source,
      firstName: name,
      unsubscribeToken:
          (res.body['token'] as String?) ??
          (sameAsBefore ? customer.leadUnsubscribeToken : null),
      countCapture: !already,
    );
    return LeadResult(
      already ? LeadOutcome.alreadySubscribed : LeadOutcome.subscribed,
    );
  }

  /// Takes the email from this phone's sign-up off the list.
  Future<LeadWithdrawOutcome> unsubscribe() async {
    final email = customer.leadEmail;
    if (email == null) return LeadWithdrawOutcome.nothingToDo;
    final token = customer.leadUnsubscribeToken;
    if (token == null) {
      await customer.giveUpLeadUnsubscribe();
      return LeadWithdrawOutcome.useEmailLink;
    }
    if (!remote.isAvailable) return LeadWithdrawOutcome.offline;

    final res = await remote.send({
      'action': 'unsubscribe',
      'email': email,
      'token': token,
      'website': '',
    });
    if (res.status == 0) return LeadWithdrawOutcome.offline;
    if (res.ok) {
      await customer.clearLead();
      return LeadWithdrawOutcome.unsubscribed;
    }
    if (res.status == 400 || res.status == 403 || res.status == 404) {
      await customer.giveUpLeadUnsubscribe();
      return LeadWithdrawOutcome.useEmailLink;
    }
    return LeadWithdrawOutcome.failed;
  }

  void _onCustomer() {
    if (_retry?.isActive ?? false) return;
    _attempt();
  }

  void _attempt() {
    if (_disposed || _busy || !customer.leadUnsubscribePending) return;
    _busy = true;
    unawaited(
      unsubscribe()
          .then((outcome) {
            if (outcome == LeadWithdrawOutcome.offline ||
                outcome == LeadWithdrawOutcome.failed) {
              final i = _attempts.clamp(0, retryDelays.length - 1);
              _attempts++;
              if (!_disposed) _retry = Timer(retryDelays[i], _attempt);
            } else {
              _attempts = 0;
            }
          })
          .whenComplete(() => _busy = false),
    );
  }

  void dispose() {
    _disposed = true;
    _retry?.cancel();
    customer.removeListener(_onCustomer);
  }
}
