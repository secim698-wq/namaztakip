# Kaza Namazı Takip — Mimari, Güvenlik ve Tehdit Modeli (V3.0)

> **[VARSAYIM]** Bu belge, mevcut `kaza_namazi_takip` (`com.kaza.takip`) Flutter/Android kaynak deposu bu çalışma alanına henüz aktarılmadığı için üretim şablonu olarak hazırlanmıştır. Yerel ortamda `flutter pub get`, `flutter analyze`, `flutter test` ve iki fiziksel Android cihaz QA senaryolarını çalıştırın.

## 1. Doğrulanmış Paket Envanteri (`pub.dev` — Aralık 2026)

| Paket | Sürüm | Rol | Güvenlik / Mimari Notu |
|---|---|---|---|
| `cryptography` | `^2.9.0` | X25519, Ed25519, HKDF-SHA-256, AES-256-GCM | Saf Dart; sıfırdan kripto yazmak yerine denetlenen ilkel algoritmalar |
| `cryptography_flutter` | `^2.3.4` | Yerel OS hızlandırma | Android `javax.crypto` delegasyonu |
| `flutter_secure_storage` | `^11.2.0` | Cihaz anahtar saklama | Android Keystore destekli; rootlu cihazda donanım sınırı mevcut |
| `local_auth` | `^2.3.0` | Biyometri / cihaz kilidi | `FlutterFragmentActivity` gerektirir |
| `sqflite` | `^2.4.6` | Yerel SQLite | `PRAGMA user_version` ile kayıpsız migrasyon |
| `sqflite_sqlcipher` | `^3.4.1` | (Opsiyonel) Şifreli DB | Düz metin DB'den kopya geçiş ve APK boyut artışı gerekir |
| `libsignal_protocol_dart` | `^0.8.2` | (Opsiyonel) Signal Double Ratchet | Tam PFS/PCS için önerilen sonraki faz |
| `firebase_core` | `^5.2.0` | Firebase başlatma | İstemci yapılandırmasında Admin anahtarı asla yer almaz |
| `firebase_auth` | `^7.2.0` | Cihaz/kullanıcı doğrulama | Room erişim kontrolü için temel kimlik |
| `cloud_firestore` | `^7.3.0` | Şifreli zarf kuyruğu | Plaintext mesaj/tür alanı kurallarla engellenir |
| `firebase_messaging` | `^17.2.0` | Opak senkron tetikleyici | Yalnızca `sync_available` taşır; force-stop teslim garantisi yoktur |
| `firebase_app_check` | `^0.5.3` | Uygulama doğrulama | Kimlik doğrulamanın yerine geçmez, ek katmandır |
| `flutter_local_notifications` | `^12.2.0` | Yerel hatırlatmalar | Kilitli/Decoy modunda içerik maskelenir |
| `timezone` / `flutter_timezone` | `^0.11.2` / `^4.1.1` | Saat dilimi | `Europe/Istanbul` fallback ile deterministik tarih hesabı |
| `workmanager` | `^0.10.10` | Arka plan senkronizasyon | Doze ve OEM pil kısıtları dahilinde çalışır |
| `connectivity_plus` | `^7.3.2` | Ağ durumu | Çevrimdışıyken gereksiz retry engellenir |
| `mobile_scanner` / `qr_flutter` | `^7.5.1` / `^4.1.0` | QR eşleştirme | QR içinde özel anahtar bulunmaz |
| `pdf` | `^3.13.1` | A4 dikey raporlama | Türkçe font gömme ve geçici dosya temizliği |
| `home_widget` | `^0.11.0` | Android ana ekran widget | Kilitli/Decoy modunda sayı/not gösterilmez |

## 2. E2EE Protokol Değerlendirmesi

- **Şu anki çekirdek (`E2eeCipherService` v1):** `X25519` anahtar anlaşması + `HKDF-SHA-256` (`pairId` ve `keyVersion` bağlamlı) + `AES-256-GCM` (96-bit CSPRNG nonce + kanonik AAD) + `Ed25519` imza + `ReplayProtectionService` (msgId + kayan sıra penceresi).
- **Dürüst sınır:** Statik X25519 anahtarlarıyla v1 protokolü **mesaj bazlı Double Ratchet PFS/PCS sağlamaz**. Anahtar yenileme (`keyVersion++`) desteklenir; ancak tam ileri gizlilik gereksinimi için kendi Double Ratchet'inizi yazmak yerine `libsignal_protocol_dart` (`^0.8.2`) entegre edilmeli ve bağımsız güvenlik testlerinden geçirilmelidir.
- **Metaveri gerçeği:** `pairId`, `senderDeviceId`, `recipientDeviceId`, `timestampUtcMs`, teslim/okundu olayları sunucu tarafından görülebilir. Mesaj türü (`DUA`, `TEXT`, `PRAYER_PROGRESS` vb.) ve metin yalnızca `ciphertext` içinde taşınır.

## 3. Android & Platform Sınırları

- `FLAG_SECURE` ekran görüntüsü, ekran kaydı ve Son Uygulamalar önizlemesini engeller; harici kamera veya rootlu cihaz belleğini engelleyemez.
- `FCM` teslimi **best-effort** çalışır. Kullanıcı uygulamayı **Zorla Durdur (Force Stop)** ettiğinde Android arka plan uyanışlarını engeller. Xiaomi/Samsung/Huawei OEM pil optimizasyonları gecikmeye yol açabilir.
- Dart ortamında çöp toplayıcı (GC) nedeniyle özel anahtarların bellekten deterministik olarak sıfırlanması garanti edilemez; `Uint8List` geçici kopyaları `finally` bloğunda sıfırlanır ve erişim süresi en kısa async kapsamda tutulur.

## 4. Öncelikli Tehdit Modeli Özeti

1. **MITM:** QR parmak izi / karşılıklı Ed25519 anahtar doğrulaması.
2. **Replay / Duplicate:** `msgId` deduplication + kayan `sequenceNumber` penceresi + idempotency key.
3. **Nonce Reuse:** Her mesaj için `Random.secure()` ile 96-bit rastgele nonce.
4. **Davet Brute-Force:** Tek kullanımlık 10 karakterlik CSPRNG kod, sunucuda yalnızca SHA-256 hash, maksimum 5 deneme, 10 dk TTL.
5. **Sunucu Veri Sızıntısı:** Firestore Rules `plaintext`, `body`, `messageType`, `privateKey` alanlarını reddeder.
6. **Cihaz Çalınması:** PIN (deneme sınırlı), biyometri (`local_auth`), Decoy modu, otomatik yaşam döngüsü kilidi.
7. **Yedek Kurcalama:** AES-256-GCM + rastgele salt + KDF + önizleme ve transaction'lı geri yükleme.
8. **Log Sızıntısı:** Hata kodları ve enum dışındaki içerik loglanmaz.

## 5. Yerel Doğrulama Komutları

```bash
cd kaza_namazi_takip
flutter pub get
dart format --output=none --set-exit-if-changed .
flutter analyze
flutter test --coverage
flutter build appbundle --release
```
