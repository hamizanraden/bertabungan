# Bertabungan

Aplikasi Android untuk mencatat saldo berbagai sumber dana dan transaksi dalam rupiah. Data disimpan di SQLite pada perangkat. Aplikasi tidak memerlukan akun atau server.

## Jalankan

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
