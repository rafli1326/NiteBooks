<p align="center">
  <img src="assets/images/nitebooks_logo.png" width="140" alt="NiteBooks Logo" />
</p>

<h1 align="center">NiteBooks</h1>
<p align="center"><strong>Your Personal Digital Library</strong></p>

---

## 1. Tentang & Filosofi

**NiteBooks** adalah aplikasi pengelola koleksi buku digital (*ebook manager*) dan pembaca untuk Android yang dirancang untuk menghadirkan pengalaman mengelola dan membaca buku secara terintegrasi, praktis, dan personal.

Mengadopsi filosofi pengelolaan koleksi ala **Playnite** serta kenyamanan membaca buku fisik ala **Librera**, NiteBooks bukan sekadar tempat membuka file ebook—melainkan perpustakaan digital pribadi yang memungkinkan Anda mengorganisasi, mempercantik, dan menikmati koleksi bacaan Anda.

---

## 2. Fitur Utama

### Intelligent Library Management
* **Rak Buku Otomatis dari Subfolder:** Subfolder level-1 di dalam folder koleksi otomatis menjadi rak buku terpisah (lengkap dengan tab rak & sekat label rak), sehingga novel, komik, dan referensi tidak tercampur.
* **Smart Metadata Merger:** Pencarian dan penggabungan metadata otomatis berdasarkan kata kunci tanpa mewajibkan penamaan file yang sempurna.
* **Cover & Metadata Editor:** Dukungan pencarian sampul buku serta penguncian (*lock*) field metadata agar tidak tertimpa saat pemindaian ulang.
* **Dukungan Multi-Format:** `EPUB`, `PDF`, `CBZ`, dan `CBR`.

### Immersive Reading Experience
* **Paginated EPUB Reader:** Pembacaan berbasis halaman menyerupai buku cetak (header judul/bab, footer nomor halaman, pengaturan margin, jarak baris, dan ukuran kertas).
* **Tekstur & Nuansa Kertas Klasik:** Pilihan tema kertas dan lipatan tengah buku yang realistis.
* **Mode Baca Fleksibel:** Dukungan arah baca **LTR** (kiri ke kanan) maupun **RTL** (kanan ke kiri untuk manga/komik).

### Personal Library Experience
* **Physical-Style Bookmark System:** Penanda halaman yang mengadaptasi konsep bookmark fisik:
  * **Smart Bookmark:** Dibuat otomatis dari sampul buku.
  * **Stock Bookmark:** Koleksi desain bawaan aplikasi.
  * **Custom Bookmark:** Unggah gambar Anda sendiri sebagai bookmark.
* **3 Mode Tampilan Pustaka:** *Bookshelf* (Rak Kayu/Slate), *Grid Poster*, dan *Master-Detail*.

---

## 3. Izin & Privasi

NiteBooks dirancang *offline-first* dan menghormati privasi pengguna:

* **Akses Penyimpanan Lokal (`MANAGE_EXTERNAL_STORAGE`):**
  * Hanya diminta dengan dialog penjelasan (*Prominent Disclosure*) saat Anda memilih **Scan Folder Koleksi** agar NiteBooks dapat membaca folder beserta subfoldernya secara otomatis.
  * Bersifat **read-only** terhadap folder pilihan Anda—NiteBooks hanya membaca file `.epub`, `.pdf`, `.cbz`, `.cbr` serta **otomatis melewati** folder sistem (`Android/data`, `Android/obb`, `Android/media`) dan folder tersembunyi (`.folder`).
  * Jika Anda memilih **Import File** satuan, izin akses semua file **tidak diperlukan** sama sekali.
* **Akses Internet (`INTERNET`):**
  * Hanya digunakan saat Anda mengunduh metadata atau mencari gambar sampul buku secara opsional melalui koneksi **HTTPS**. Tidak ada pelacakan, iklan, atau pengunggahan file buku pribadi Anda.
* **Backup Nonaktif (`allowBackup="false"`):**
  * Data lokal aplikasi tidak dicadangkan secara otomatis ke cloud sistem.
