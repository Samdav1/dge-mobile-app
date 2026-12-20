import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'workspace_api.dart';

final rideFeedbackProvider = Provider<RideFeedback>((_) => RideFeedback());

class RideFeedback {
  static const _storage = FlutterSecureStorage(
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock_this_device,
    ),
  );

  final _reviewed = <String>{};
  final _submitting = <String>{};

  String _key(String id) => 'dge_ride_feedback_${Uri.encodeComponent(id)}';

  Future<bool> reviewed(String id) async {
    if (_reviewed.contains(id)) return true;
    try {
      if (await _storage.read(key: _key(id)) == 'submitted') {
        _reviewed.add(id);
      }
    } on PlatformException {
      // Keep the in-memory record if device storage is unavailable.
    } on MissingPluginException {
      // Device storage may be unavailable on this platform.
    }
    return _reviewed.contains(id);
  }

  Future<void> submit(
    WorkspaceApi api,
    String id, {
    required int rating,
    required String comment,
  }) async {
    if (!_submitting.add(id)) {
      throw const WorkspaceFailure('Your feedback is already being sent.');
    }
    try {
      if (await reviewed(id)) return;
      await api.write(
        'drivers/trips/${Uri.encodeComponent(id)}/review',
        data: {'rating': rating, 'comment': comment},
      );
      _reviewed.add(id);
      try {
        await _storage.write(key: _key(id), value: 'submitted');
      } on PlatformException {
        // The review was already saved by the server.
      } on MissingPluginException {
        // The review was already saved by the server.
      }
    } finally {
      _submitting.remove(id);
    }
  }
}
