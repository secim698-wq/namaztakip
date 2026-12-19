# Kaza Namazı Takip — Çevrimdışı (Offline-First) Android APK Projesi

## Neden Flutter Seçildi?
1. **Dikey A4 Vektör PDF Üretimi:** `pdf` + `printing` paketleri sayesinde 210×297 mm, 3 eşit sütunlu ve kalın puntolu PDF dosyaları DPI kaybı veya taşma olmadan doğrudan cihazda çevrimdışı üretilir.
2. **Güvenilir Yerel Veritabanı & Geri Al (Undo):** `sqflite` transaction desteği ile tek dokunuş boyama, toplu set tamamlama, notlar ve işlem geçmişi internet olmadan güvenle saklanır.
3. **Tek Kod Tabanından Duyarlı Arayüz:** `LayoutBuilder` ile telefonda 1 sütun, tablet/geniş ekranda 3 sütun yoğun grid düzeni doğal olarak çalışır.

## Klasör Ağacı
```
android_app/
├── pubspec.yaml
├── analysis_options.yaml
├── .github/workflows/build-apk.yml
├── android/
│   ├── settings.gradle.kts
│   ├── build.gradle.kts
│   ├── gradle.properties
│   ├── key.properties.example
│   └── app/
│       ├── build.gradle.kts
│       ├── proguard-rules.pro
│       └── src/main/
│           ├── AndroidManifest.xml
│           └── kotlin/com/kaza/takip/MainActivity.kt
├── lib/
│   ├── main.dart
│   ├── models/kaza_models.dart
│   ├── data/database_helper.dart
│   ├── services/
│   │   ├── calculation_service.dart
│   │   ├── notification_service.dart
│   │   ├── pdf_export_service.dart
│   │   └── security_service.dart
│   ├── state/kaza_controller.dart
│   ├── theme/app_theme.dart
│   ├── widgets/day_kaza_card.dart
│   └── screens/
│       ├── home_screen.dart
│       ├── stats_screen.dart
│       ├── settings_screen.dart
│       └── lock_screen.dart
├── assets/fonts/                    # Plus Jakarta Sans TTF dosyaları dahil
└── test/calculation_service_test.dart
```

## Font Kurulumu
Aşağıdaki **Plus Jakarta Sans** TTF dosyaları `assets/fonts/` klasörüne **hazır olarak eklenmiştir**; ekstra bir indirme gerekmez:
- `PlusJakartaSans-Regular.ttf`
- `PlusJakartaSans-SemiBold.ttf`
- `PlusJakartaSans-Bold.ttf`
- `PlusJakartaSans-ExtraBold.ttf`

## İmzalı Release Keystore Oluşturma
```bash
keytool -genkey -v -keystore kaza-release.jks -keyalg RSA -keysize 2048 -validity 10000 -alias kaza-upload
cp android/key.properties.example android/key.properties
```
`android/key.properties` dosyasını kendi şifre ve yolunuzla doldurun (bu dosyayı git'e eklemeyin).

## Yerel Derleme
```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release --split-per-abi
```

## GitHub Actions ile İmzalı APK
Depo **Settings → Secrets and variables → Actions** bölümüne şu secret'ları ekleyin:
- `ANDROID_KEYSTORE_BASE64`: `base64 -w 0 kaza-release.jks` çıktısı
- `ANDROID_KEYSTORE_PASSWORD`
- `ANDROID_KEY_ALIAS` (`kaza-upload`)
- `ANDROID_KEY_PASSWORD`

`main` dalına her push veya `v*` etiketi sonrasında imzalı APK dosyaları GitHub Actions **Artifacts** altında hazır olur.
