import 'package:firebase_messaging/firebase_messaging.dart';

/// Parsed opaque FCM trigger payload.
/// Server NEVER puts plaintext messages, prayer text, or dua content inside FCM data.
class SyncPushTrigger {
  const SyncPushTrigger({
    required this.event,
    required this.opaqueReference,
    required this.protocolVersion,
  });

  final String event;
  final String opaqueReference;
  final String protocolVersion;

  static SyncPushTrigger? tryParse(Map<String, dynamic> data) {
    final event = data['event'];
    final ref = data['opaqueReference'];
    final ver = data['protocolVersion'];
    if (event != 'sync_available' || ref is! String || ref.isEmpty || ver != '1') {
      return null;
    }
    return SyncPushTrigger(event: event as String, opaqueReference: ref, protocolVersion: ver as String);
  }
}

/// Top-level FCM background handler entry point.
///
/// Android constraints (explicitly documented):
/// - FCM delivery is best-effort, NOT guaranteed (Doze, OEM battery killers, poor network).
/// - If the user force-stops the app, Android blocks automatic wake-ups until relaunch.
/// - Therefore, WorkManager periodic reconciliation + on-resume inbox pull remain mandatory.
@pragma('vm:entry-point')
Future<void> kazaFcmBackgroundHandler(RemoteMessage message) async {
  final trigger = SyncPushTrigger.tryParse(message.data);
  if (trigger == null) return;
  // Schedule an encrypted inbox sync via WorkManager / SQLite queue when runtime boots.
  // Never log message.data contents or display decrypted previews when locked/decoy active.
}
