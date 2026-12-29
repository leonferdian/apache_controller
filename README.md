# XAMPP Apache Controller & Live Tray Monitor

Utilitas desktop ringan untuk Windows tanpa dependensi eksternal (dibangun dengan **PowerShell WinForms** dan **VBScript launcher**) untuk mengontrol (`Start`, `Stop`, `Restart`) serta memantau layanan Apache XAMPP (`httpd.exe`) secara langsung melalui jendela *dark mode* ringkas dan **Windows System Tray**.

---

## Fitur Utama

- **Kontrol Langsung Apache (`httpd.exe`)**: Jalankan (`Start`), hentikan (`Stop`), dan mulai ulang (`Restart`) proses Apache XAMPP di latar belakang (`-WindowStyle Hidden`) beserta pembersihan otomatis file `httpd.pid` yang tertinggal (*stale*).
- **Penghentian Aman dengan Eskalasi UAC**: Menghentikan Windows Service berawalan `Apache*` (jika sedang berjalan) dan mengakhiri pohon proses `httpd.exe` menggunakan `taskkill.exe /F /T`. Apabila proses menolak ditutup karena dijalankan sebagai Administrator, aplikasi akan menampilkan prompt konfirmasi untuk mengulang dengan izin Administrator (UAC / `-Verb RunAs`).
- **Pemantauan *Real-Time***: Memeriksa status proses setiap `1,5` detik (`$timer.Interval = 1500`) dan menampilkan status (`RUNNING`, `STOPPED`, `STARTING`, `STOPPING`), `PID`, serta *uptime* (`HH:MM:SS`).
- **Deteksi Kegagalan *Startup***: Menangkap *exit code* jika `httpd.exe` langsung keluar atau melebihi batas waktu `10` detik (`$actionTimeout = 10`), lalu menampilkan peringatan untuk memeriksa konflik port `80`/`443` atau `error.log`.
- **Integrasi Windows System Tray**: Ikon tray berubah warna secara dinamis sesuai status (Hijau = *Running*, Merah = *Stopped*, Kuning/Amber = *Starting/Stopping*). Mendukung klik kiri untuk *toggle* tampil/sembunyi panel dan klik kanan untuk menu konteks lengkap.
- **Antarmuka *Dark Mode* Ringkas**: Jendela *frameless* berukuran `360 × 248` dengan *header* yang dapat digeser (*draggable*), dukungan sudut membulat Windows 11 melalui `dwmapi.dll`, tombol `PIN` (*Always on Top*), perilaku *hide-to-tray* saat tombol minimize/close ditekan, dan tautan cepat `Open localhost`.
- **Proteksi *Single-Instance***: Menggunakan mutex `Local\XamppApacheMonitorMutex` untuk mencegah lebih dari satu instance monitor berjalan bersamaan.
- **Peluncuran Senyap (*Silent Launch*)**: File `ApacheControl.vbs` menjalankan skrip PowerShell secara tersembunyi tanpa memunculkan kilatan jendela konsol.

---

## Prasyarat

- **OS**: Windows 10 / Windows 11
- **PowerShell**: Windows PowerShell 5.1+ dengan .NET `System.Windows.Forms` dan `System.Drawing` (bawaan Windows)
- **Windows Script Host**: `wscript.exe` (bawaan Windows) untuk menjalankan `ApacheControl.vbs`
- **XAMPP**: Terpasang di sistem (lokasi default: `C:\xampp`)

---

## Struktur Proyek

| File | Deskripsi |
| --- | --- |
| `ApacheControl.vbs` | *Launcher* VBScript untuk menjalankan `ApacheMonitor.ps1` secara tersembunyi (`-WindowStyle Hidden`, `-STA`, `-ExecutionPolicy Bypass`). |
| `ApacheMonitor.ps1` | Aplikasi utama GUI WinForms, pemantau status *real-time*, pengendali proses Apache, dan ikon System Tray. |
| `LICENSE` | Lisensi MIT proyek. |
| `README.md` | Dokumentasi penggunaan dan konfigurasi aplikasi. |

---

## Instalasi & Cara Menjalankan

### 1. Clone Repository

```powershell
git clone https://github.com/leonferdian/apache_controller.git
cd apache_controller
```

### 2. Jalankan Aplikasi

**Cara yang direkomendasikan (tanpa jendela konsol):**
Klik ganda file `ApacheControl.vbs`.

**Cara alternatif melalui PowerShell:**

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File ".\ApacheMonitor.ps1"
```

### 3. Opsional: *Auto-Start* Bersama Windows

1. Tekan `Win + R`, ketik `shell:startup`, lalu tekan **Enter**.
2. Buat *shortcut* ke file `ApacheControl.vbs` di dalam folder Startup tersebut.

---

## Konfigurasi

Pengaturan default berada di bagian atas file `ApacheMonitor.ps1` (baris 10–15) dan dapat disesuaikan jika lokasi instalasi XAMPP atau URL layanan berbeda:

| Variabel | Nilai Default | Keterangan |
| --- | --- | --- |
| `$xamppPath` | `"C:\xampp"` | Direktori root instalasi XAMPP. |
| `$httpdExe` | `C:\xampp\apache\bin\httpd.exe` | Lokasi executable Apache (diturunkan dari `$xamppPath`). |
| `$pidFile` | `C:\xampp\apache\logs\httpd.pid` | File PID Apache yang dibersihkan saat *stale* (diturunkan dari `$xamppPath`). |
| `$errorLog` | `C:\xampp\apache\logs\error.log` | Lokasi log error Apache untuk referensi saat gagal *start*. |
| `$serviceUrl` | `"http://localhost"` | URL yang dibuka oleh tautan/menu `Open localhost`. |
| `$actionTimeout` | `10` | Batas waktu tunggu (dalam detik) sebelum peringatan *startup* ditampilkan. |

---

## Panduan Kontrol UI & System Tray

### Kontrol Jendela Utama

| Elemen | Fungsi |
| --- | --- |
| **Header Bar** | Klik dan seret (*drag*) untuk memindahkan posisi jendela. |
| **`PIN`** | Mengaktifkan/menonaktifkan mode *Always on Top*. |
| **`–` (Minimize)** | Menyembunyikan jendela ke area *hidden icons* (system tray). |
| **`×` (Close)** | Menyembunyikan jendela ke system tray tanpa menghentikan monitor. |
| **`Start`** | Menjalankan `httpd.exe` (aktif saat status *Stopped*). |
| **`Stop`** | Menghentikan layanan/proses Apache (aktif saat status *Running*). |
| **`Restart`** | Menghentikan lalu menjalankan kembali Apache (aktif saat status *Running*). |
| **`Open localhost`** | Membuka `$serviceUrl` (`http://localhost`) di browser default. |
| **`Exit App`** | Menutup aplikasi monitor sepenuhnya. |

### System Tray

- **Klik Kiri**: Menampilkan atau menyembunyikan jendela kontrol (*toggle*).
- **Klik Kanan**: Membuka menu konteks dengan opsi:
  - `Open Control Panel`
  - `Status: ...` (indikator status dan PID saat berjalan)
  - `Start Apache` / `Stop Apache` / `Restart Apache`
  - `Open localhost`
  - `Exit Monitor`

> **Catatan:** Memilih **`Exit App`** atau **`Exit Monitor`** hanya menutup aplikasi monitor dan **tidak** menghentikan layanan Apache yang sedang berjalan.

---

## Pemecahan Masalah (Troubleshooting)

- **`Apache executable not found`**
  Pastikan XAMPP sudah terpasang. Jika tidak berada di `C:\xampp`, perbarui nilai `$xamppPath` di bagian atas `ApacheMonitor.ps1`.
- **`Apache exited immediately` atau `Apache failed to start`**
  Periksa apakah port `80` atau `443` sedang digunakan aplikasi lain, lalu cek detail error pada `C:\xampp\apache\logs\error.log`.
- **Gagal menghentikan Apache (`Could not stop Apache normally`)**
  Apache kemungkinan dijalankan dengan hak akses Administrator. Klik **Yes** pada dialog yang muncul dan setujui prompt UAC untuk menghentikannya dengan elevasi Administrator.
- **`Apache Monitor is already running`**
  Aplikasi monitor sudah aktif di latar belakang. Klik ikon panah atas (`^`) di *hidden icons* pada System Tray lalu klik ikon Apache Monitor (lingkaran hijau/merah/kuning) untuk membuka kembali panel.

---

## Lisensi

Proyek ini dirilis di bawah lisensi **MIT License** — lihat file [LICENSE](LICENSE) untuk detail lengkap.

Copyright (c) 2026 leon ferdian
