# Bertabungan

Aplikasi Android dan Windows untuk mencatat saldo berbagai sumber dana dan transaksi dalam rupiah. Data disimpan di SQLite pada perangkat. Aplikasi tidak memerlukan akun atau server.

## Uji di Windows dari VS Code

Pasang ekstensi Flutter di VS Code dan komponen **Desktop development with C++** lewat Visual Studio Installer. Jalankan `flutter doctor -v` untuk memeriksa dukungan Windows. Aktifkan Developer Mode Windows jika Flutter meminta dukungan symlink.

Dari folder yang memuat `pubspec.yaml`, jalankan `flutter pub get`, lalu `flutter run -d windows`. Di VS Code kamu juga bisa memilih **Bertabungan (Windows)** dari Run and Debug lalu menekan F5. Saldo dan transaksi manual tersimpan di `%LOCALAPPDATA%\Bertabungan`. Automasi GoPay hanya tersedia di Android.

## Jalankan di Android

Gunakan Flutter 3.38.5 atau yang lebih baru, Android SDK 36, dan JDK 17 atau 21. Tes SQLite di Linux memerlukan pustaka pengembangan SQLite (misalnya `libsqlite3-dev` di Debian atau Ubuntu). Hubungkan perangkat Android melalui USB debugging, lalu jalankan dari direktori repo.

```sh
flutter pub get
flutter analyze
flutter test
flutter run
```

Gunakan `flutter build apk --debug` untuk membuat APK uji. APK ini memakai penandatanganan pengembangan.

## Coba alurnya

1. Tambahkan sumber dana dan saldo awal. Untuk mengoreksi saldo, ketuk sumber dana di Ringkasan.
2. Catat pembayaran, pemasukan, transfer, atau top up. Pindah dana antar sumber hanya mengurangi total sebesar biaya admin.
3. Untuk automasi, tambahkan sumber jenis e-wallet, lalu buka Pengaturan dan pilih sumber saldo GoPay. Ketuk **Aktifkan GoPay**, beri **Akses notifikasi** di pengaturan Android, lalu ketuk **Aktifkan GoPay** lagi.
4. Lakukan pembayaran GoPay. Jika format notifikasinya dikenali, pembayaran masuk ke Riwayat. Format yang tidak jelas diabaikan.
5. Untuk top up yang terdeteksi, buka **Top up perlu konfirmasi**, pilih sumber dana atau **Di luar Bertabungan**, lalu simpan. Jika kamu sudah mencatat top up yang sama secara manual, tekan lama pada item yang masih menunggu dan hapus agar tidak tercatat dua kali.

Automasi MVP hanya memproses notifikasi GoPay Android. Bank dan e-wallet lain bisa dicatat manual. Format notifikasi dan keberlangsungan layanan saat aplikasi ditutup bergantung pada perangkat dan versi GoPay. Verifikasi di perangkat dengan melakukan satu pembayaran dan satu top up setelah meninggalkan layar aplikasi, lalu periksa nominal dan jumlah catatannya saat membuka kembali Bertabungan. Raw notifikasi tidak disimpan di buku transaksi.

Plugin notifikasi berbasis `flutter_notification_listener_plus` 1.4.0. Salinan lokal menyaring paket asal sebelum membaca isi notifikasi dan menghapus log payload upstream. Lihat [catatan upstream](third_party/notification_listener/UPSTREAM.md).

## Distribusi APK di luar Google Play

Gunakan kunci rilis milik pengembang. Simpan keystore di luar repositori dan cadangkan secara aman untuk pembaruan. Buat berkas lokal `android/key.properties` dengan empat properti berikut. Gunakan jalur absolut ke keystore atau jalur relatif terhadap folder `android/`.

```properties
storeFile=/path/to/bertabungan.jks
storePassword=<kata sandi keystore>
keyAlias=<alias kunci>
keyPassword=<kata sandi kunci>
```

Jalankan `flutter build apk --release --target-platform android-arm64`. Periksa sertifikat dengan `apksigner verify --print-certs build/app/outputs/flutter-apk/app-release.apk`. Untuk distribusi terverifikasi, selesaikan [verifikasi pengembang Android](https://developer.android.com/developer-verification) dan daftarkan paket `id.bertabungan.bertabungan` dengan sertifikat rilis sesuai petunjuk konsol. APK uji v0.1.0 di GitHub memakai sertifikat debug. Android memerlukan tanda tangan yang kompatibel untuk memperbarui instalasi yang sudah ada.
