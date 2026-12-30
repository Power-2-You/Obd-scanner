import 'package:flutter/foundation.dart';

import 'profile_questions.dart';

/// The one thing the app would like to ask for next. The profile nudge shows
/// exactly one of these at a time, and always lets the person skip it.
@immutable
sealed class ProfileStep {
  const ProfileStep();

  /// Key used to snooze this step. For a question it is the question id.
  String get key;
}

/// "Register your scanner" – the person has not added a product yet.
final class RegisterProduct extends ProfileStep {
  const RegisterProduct();
  @override
  String get key => 'register_product';
}

/// One single-tap question from [ProfileQuestions].
final class AnswerQuestion extends ProfileStep {
  const AnswerQuestion(this.question);
  final ProfileQuestion question;
  @override
  String get key => question.id;
}

/// No email on file (a guest, or a profile without one).
final class AddEmail extends ProfileStep {
  const AddEmail();
  @override
  String get key => 'add_email';
}

/// First name, state or postcode is still missing.
final class CompleteDetails extends ProfileStep {
  const CompleteDetails();
  @override
  String get key => 'complete_details';
}
