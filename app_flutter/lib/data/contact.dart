/// Who should know where its owner is. The message leaves from the phone.
library;

import 'api.dart';

class SafetyContact {
  const SafetyContact({
    required this.name,
    required this.phone,
    this.onStart = true,
    this.onArrive = true,
    this.onLate = false,
  });

  factory SafetyContact.fromJson(Map<String, dynamic> json) => SafetyContact(
        name: json['name'] as String,
        phone: json['phone'] as String,
        onStart: json['on_start'] as bool? ?? false,
        onArrive: json['on_arrive'] as bool? ?? false,
        onLate: json['on_late'] as bool? ?? false,
      );

  final String name;
  final String phone;
  final bool onStart;
  final bool onArrive;
  final bool onLate;

  SafetyContact copyWith({bool? onStart, bool? onArrive, bool? onLate}) => SafetyContact(
        name: name,
        phone: phone,
        onStart: onStart ?? this.onStart,
        onArrive: onArrive ?? this.onArrive,
        onLate: onLate ?? this.onLate,
      );

  Map<String, Object?> toJson() => {
        'name': name,
        'phone': phone,
        'on_start': onStart,
        'on_arrive': onArrive,
        'on_late': onLate,
      };

  /// Opens the phone's own messages with [text] written.
  Uri sms(String text) => Uri.parse('sms:$phone?body=${Uri.encodeComponent(text)}');
}

extension ContactApi on Api {
  Future<SafetyContact?> safetyContact() async {
    final body = await request('GET', '/v1/me/safety-contact') as Map;
    final contact = body['contact'];
    return contact is Map ? SafetyContact.fromJson(contact.cast<String, dynamic>()) : null;
  }

  Future<void> setSafetyContact(SafetyContact contact) =>
      request('PUT', '/v1/me/safety-contact', body: contact.toJson());

  Future<void> removeSafetyContact() => request('DELETE', '/v1/me/safety-contact');
}
