export interface BlueprintFile {
  path: string;
  layer: string;
  summaryTr: string;
  summaryEn: string;
  snippet: string;
}

export const ANDROID_BLUEPRINT_FILES: BlueprintFile[] = [
  {
    path: 'kaza_namazi_takip/pubspec.yaml',
    layer: 'Dependencies',
    summaryTr: 'Aralık 2026 pub.dev üzerinden doğrulanmış kararlı sürümler (cryptography, sqflite, firebase, notifications, pdf, home_widget).',
    summaryEn: 'Verified stable pub.dev dependencies (cryptography, sqflite, firebase, notifications, pdf, home_widget).',
    snippet: `dependencies:
  sqflite: ^2.4.6
  flutter_secure_storage: ^11.2.0
  local_auth: ^2.3.0
  cryptography: ^2.9.0
  cryptography_flutter: ^2.3.4
  firebase_core: ^5.2.0
  firebase_auth: ^7.2.0
  cloud_firestore: ^7.3.0
  firebase_messaging: ^17.2.0
  firebase_app_check: ^0.5.3
  flutter_local_notifications: ^12.2.0
  timezone: ^0.11.2
  flutter_timezone: ^4.1.1
  workmanager: ^0.10.10
  pdf: ^3.13.1
  home_widget: ^0.11.0`,
  },
  {
    path: 'kaza_namazi_takip/lib/core/crypto/e2ee_cipher_service.dart',
    layer: 'Crypto',
    summaryTr: 'X25519 + HKDF-SHA-256 + AES-256-GCM (AAD bağlı) + Ed25519 imza + replay koruma penceresi. Signal Double Ratchet sınırı açıkça belgelenmiştir.',
    summaryEn: 'X25519 + HKDF-SHA-256 + AES-256-GCM (AAD-bound) + Ed25519 signatures + sliding replay window.',
    snippet: `// Protocol v1: Authenticated E2EE envelope
// For full per-message Double Ratchet PFS/PCS, audit & adopt libsignal_protocol_dart: ^0.8.2
final secretBox = await _aesGcm.encrypt(
  plaintext,
  secretKey: sessionKey,
  nonce: nonce,
  aad: draft.buildCanonicalAad(),
);`,
  },
  {
    path: 'kaza_namazi_takip/lib/features/pairing/pairing_service.dart',
    layer: 'Pairing',
    summaryTr: 'CSPRNG tek kullanımlık 10 haneli davet kodu, sunucuda yalnızca SHA-256 hash, maksimum 5 deneme, 10 dakika TTL ve özel anahtar içermeyen QR yükü.',
    summaryEn: 'Single-use CSPRNG 10-char invite code, SHA-256 hash only on server, 5 max attempts, 10 min TTL.',
    snippet: `final digest = await _sha256.hash(
  utf8.encode('kaza_inv_v1|\$invitationId|\$normalized'),
);`,
  },
  {
    path: 'kaza_namazi_takip/lib/data/database/database_migration_manager.dart',
    layer: 'SQLite',
    summaryTr: 'Mevcut prayer_marks, streak_freezes ve day_notes tablolarını koruyan PRAGMA user_version v1→v6 transaction tabanlı ve idempotent migrasyon yöneticisi.',
    summaryEn: 'Transactional, idempotent PRAGMA user_version v1→v6 migration manager preserving v1 tables.',
    snippet: `await db.transaction((txn) async {
  // v1 preserved: prayer_marks, streak_freezes, day_notes
  // v2..v6 added: paired_devices, outbox_messages, processed_messages, action_history, backup_metadata
  await txn.execute('PRAGMA user_version = \$targetVersion');
});`,
  },
  {
    path: 'kaza_namazi_takip/android/app/src/main/kotlin/com/kaza/takip/MainActivity.kt',
    layer: 'Android Native',
    summaryTr: 'local_auth uyumlu FlutterFragmentActivity ve dinamik FLAG_SECURE kontrolü sağlayan MethodChannel (com.kaza.takip/secure_window).',
    summaryEn: 'FlutterFragmentActivity for local_auth with MethodChannel FLAG_SECURE window protection.',
    snippet: `override fun onCreate(savedInstanceState: Bundle?) {
  super.onCreate(savedInstanceState)
  window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
}`,
  },
  {
    path: 'kaza_namazi_takip/backend/firestore.rules',
    layer: 'Firebase Security',
    summaryTr: 'Düz metin mesaj, mesaj türü ve özel anahtar yüklemelerini engelleyen; oda üyeliği ve cihaz sahipliği zorunlu Firestore güvenlik kuralları.',
    summaryEn: 'Hardened Firestore rules blocking plaintext payloads, messageType leaks, and unauthorized room reads.',
    snippet: `&& !('plaintext' in request.resource.data)
&& !('messageType' in request.resource.data)
&& !('body' in request.resource.data);`,
  },
  {
    path: 'kaza_namazi_takip/lib/core/timezone/timezone_service.dart',
    layer: 'Timezone',
    summaryTr: 'Europe/Istanbul fallback destekli saat dilimi başlatma, test edilebilir Clock soyutlaması ve DST etkisinden bağımsız gün numarası hesabı.',
    summaryEn: 'Timezone init with Europe/Istanbul fallback, testable Clock abstraction, and DST-safe day indices.',
    snippet: `if (tz.timeZoneDatabase.locations.containsKey(candidate)) {
  _activeZoneName = candidate;
} else {
  _activeZoneName = 'Europe/Istanbul';
}`,
  },
  {
    path: 'kaza_namazi_takip/lib/features/messaging/fcm_background_handler.dart',
    layer: 'FCM',
    summaryTr: 'Yalnızca opak sync_available tetikleyicisi ayrıştırır; force-stop ve OEM pil kısıtları açıkça dokümante edilmiştir.',
    summaryEn: 'Opaque sync_available push trigger only; zero plaintext and explicit Android force-stop caveat.',
    snippet: `if (event != 'sync_available' || ref is! String || ver != '1') {
  return null;
}`,
  },
];

export const VERIFIED_PACKAGES = [
  { name: 'cryptography', version: '^2.9.0', role: 'X25519 / Ed25519 / HKDF / AES-256-GCM' },
  { name: 'cryptography_flutter', version: '^2.3.4', role: 'Android javax.crypto hızlandırma' },
  { name: 'flutter_secure_storage', version: '^11.2.0', role: 'Android Keystore saklama' },
  { name: 'local_auth', version: '^2.3.0', role: 'Biyometri & cihaz kilidi' },
  { name: 'sqflite', version: '^2.4.6', role: 'Yerel SQLite veritabanı' },
  { name: 'firebase_core', version: '^5.2.0', role: 'Firebase çekirdek' },
  { name: 'firebase_auth', version: '^7.2.0', role: 'Cihaz kimlik doğrulama' },
  { name: 'cloud_firestore', version: '^7.3.0', role: 'Şifreli zarf kuyruğu' },
  { name: 'firebase_messaging', version: '^17.2.0', role: 'Opak sync tetikleyici' },
  { name: 'firebase_app_check', version: '^0.5.3', role: 'Uygulama doğrulama' },
  { name: 'flutter_local_notifications', version: '^12.2.0', role: 'Gizli bildirimler' },
  { name: 'timezone', version: '^0.11.2', role: 'Saat dilimi veritabanı' },
  { name: 'flutter_timezone', version: '^4.1.1', role: 'Cihaz saat dilimi algılama' },
  { name: 'workmanager', version: '^0.10.10', role: 'Arka plan senkronizasyon' },
  { name: 'pdf', version: '^3.13.1', role: 'A4 dikey raporlama' },
  { name: 'mobile_scanner', version: '^7.5.1', role: 'QR tarama' },
  { name: 'qr_flutter', version: '^4.1.0', role: 'QR üretme' },
  { name: 'home_widget', version: '^0.11.0', role: 'Ana ekran widget' },
  { name: 'connectivity_plus', version: '^7.3.2', role: 'Ağ durumu izleme' },
];
