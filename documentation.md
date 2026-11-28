# Dokumentasi Proyek & Progress — My Library (v1.0.0-beta.7)

Dokumentasi ini merangkum arsitektur terkini, fitur yang sudah diimplementasikan, hasil reverse engineering aplikasi SideBooks, penanganan Open With file eksternal khusus ebook (anti-intersepsi XAPK/APK), pengujian otomatis, serta status build beta aplikasi **My Library** (Tablet Ebook & Comic Manager berbasis Flutter).

---

## 1. Informasi Build & Konfigurasi Proyek

| Item | Detail Terverifikasi |
| :--- | :--- |
| **Nama Aplikasi** | My Library (`com.mylibrary.tablet.my_library`) |
| **Versi Beta** | `1.0.0-beta.7` (build number `7`) |
| **Framework & SDK** | Flutter / Dart SDK `^3.13.5` |
| **Target Android** | `minSdk >= 24`, `compileSdk = 37`, Java/JVM 17 |
| **State Management** | `flutter_riverpod` (`^3.5.0`) |
| **Database Lokal** | `sqflite` (`^2.4.6`), `path_provider` (`^2.1.6`) |
| **Arsitektur ABI APK** | Universal APK (`arm64-v8a`, `armeabi-v7a`, `x86_64`) |
| **File APK Beta** | `build/app/outputs/flutter-apk/my-library-v1.0.0-beta.7.apk` & salinan di folder `~/Downloads/my-library-v1.0.0-beta.7.apk` |
| **Status Instalasi** | Siap dipasang di emulator tablet (`emulator-5554`, `versionName: 1.0.0-beta.7`, `versionCode: 7`) |

> **Catatan Signing Release:** `android/app/build.gradle.kts` masih memakai `signingConfig = signingConfigs.getByName("debug")` untuk build `release` agar APK beta dapat langsung di-sideload untuk pengujian. Untuk rilis produksi publik nantinya perlu mengganti ke keystore release khusus.

---

## 2. Struktur Kode Terimplementasi

```text
lib/
├── main.dart                                # Entry point ProviderScope + MyLibraryApp
├── app.dart                                 # MaterialApp reaktif (theme, darkTheme, themeMode)
├── models/
│   └── book.dart                            # Book, BookFormat, ReadingDirection, Bookmark, MetadataCandidate
├── data/
│   ├── database_helper.dart                 # SQLite schema v1 (books, bookmarks, scan_folders, settings)
│   └── book_repository.dart                 # CRUD buku/bookmark/folder/settings & cover versioning
├── providers/
│   └── library_providers.dart               # ShelfStyle, LibraryViewMode, SortField, LibraryFilterNotifier, LibraryBooksNotifier
├── services/
│   ├── metadata/
│   │   └── metadata_provider.dart           # GoogleBooks, OpenLibrary, Goodreads, AniList, ComicVine, Wikipedia + MetadataScraperManager
│   ├── parsers/
│   │   ├── document_parser.dart             # ParsedMetadata, TocEntry, EpubParagraph, EpubChapter
│   │   ├── epub_parser.dart                 # Parsing EPUB (OPF/NCX/HTML via archive, xml, html)
│   │   ├── epub_paginator.dart              # Paginasi dinamis sesuai TextScaler, margin, dan ukuran layar
│   │   ├── pdf_parser.dart                  # Ekstraksi metadata & cover awal PDF (pdfx)
│   │   └── cbz_cbr_parser.dart              # Parsing CBZ (archive) & ekstrak CBR (rar) + natural sort
│   └── scanner/
│       ├── filename_cleaner.dart            # Pembersihan judul dari nama file & ekstraksi ISBN-10/ISBN-13
│       └── library_scanner.dart             # In-place recursive scanning folder/file tunggal tanpa duplikasi
└── ui/
    ├── theme/
    │   └── app_theme.dart                   # AppThemeMode, ReaderPaletteMode, AppTheme (dark & light)
    ├── library/
    │   ├── library_screen.dart              # Header minimalis, Filter dialog, tema aplikasi & rak, pengaturan
    │   ├── bookshelf_view.dart              # Rak buku skeuomorfik 3D + efek ketebalan halaman kertas
    │   ├── grid_poster_view.dart            # Tampilan Grid dengan slider skala thumbnail (0.7–1.5)
    │   ├── master_detail_view.dart          # Split daftar buku + Hero detail panel
    │   └── widgets/
    │       └── book_cover_widget.dart       # CoverDimensionCache & AdaptiveCoverLayout anti-crop
    ├── metadata/
    │   ├── metadata_search_dialog.dart      # Pencarian & perbandingan kandidat metadata ala Playnite
    │   └── metadata_editor_sheet.dart       # Editor metadata manual, custom cover (galeri/URL), & field locks
    └── reader/
        ├── reader_screen.dart               # Engine baca EPUB, PDF, CBZ, CBR + HUD & persistensi
        ├── page_curl_widget.dart            # Fisika 3D page curl, cover-first, spread rapat tengah, LTR/RTL
        └── reader_overlays.dart             # ReaderSettingsPanel & ReaderNavigationSheet (TOC & Bookmark)
```

---

## 3. Progress Fitur yang Sudah Selesai

### A. Tampilan Pustaka & Kustomisasi Visual
1. **3 Mode Tampilan Koleksi (`LibraryViewMode`)**:
   - **Rak Buku (`bookshelf`)**: Papan rak realistis dengan 5 preset `ShelfStyle` yang dapat dipilih langsung dari ikon palet:
     - *Kayu Ek Hangat* (`warmOak`) dan *Walnut Gelap* (`walnutDark`) dengan serat kayu halus (`_WoodGrainSpec.natural`).
     - *Minimalis Terang* (`modernMinimal`) (`_WoodGrainSpec.minimal`).
     - *Modern Slate Gelap* (`slateDark`) dan *Modern Slate Terang* (`slateLight`) dengan permukaan matte tanpa serat kayu (`_ShelfSurfaceMode.matteSlate`).
   - **Grid Poster (`grid`)**: Tata letak kartu modern dengan slider ukuran poster (`0.7` hingga `1.5`), judul, penulis/format, dan persentase progres baca.
   - **Split Detail (`masterDetail`)**: Daftar koleksi di kiri dan Hero Detail di kanan dengan blurred backdrop cover, chip metadata (format, tahun, penerbit, jumlah halaman, arah baca), tombol baca cepat, tag genre, dan sinopsis lengkap. Posisi hero, sampul, dan detail selalu terjangkar di bagian paling atas (`CrossAxisAlignment.stretch`, `StackFit.expand`, dan hero `CrossAxisAlignment.start`).
2. **Sampul Buku Dinamis & Efek Buku 3D (`book_cover_widget.dart`, `bookshelf_view.dart`)**:
   - `CoverDimensionCache` membaca dimensi header gambar sampul tanpa mendecode penuh bitmap, lalu `AdaptiveCoverLayout` menyesuaikan bingkai dengan rasio asli gambar (`0.45`–`1.45`) menggunakan `BoxFit.contain` agar sampul tidak terpotong di rak, grid, maupun split detail.
   - `_PaperEdgePainter` menggambar efek ketebalan blok kertas (termasuk bayangan sampul depan, guratan halaman, dan papan sampul belakang) yang menyesuaikan `pageCount`.
3. **Header Minimalis & Filter Terpadu (`library_screen.dart`)**:
   - Satu bilah header bersih (`_MinimalLibraryHeader`) yang memuat pencarian real-time, tombol pill *Filter* (`_LibraryFilterDialog` yang menyatukan Urutkan, Format, dan Genre), pemilih mode tampilan, tombol tema (`_ThemeMenuButton`), dan menu aksi (`_ActionsMenuButton`).
4. **Tema Aplikasi Gelap & Terang (`AppThemeMode`)**:
   - Opsi `Gelap` (`AppTheme.darkLibraryTheme`) dan `Terang` (`AppTheme.lightLibraryTheme`) tersedia di tombol palet header pada seluruh mode tampilan serta di dialog **Pengaturan Aplikasi & Pustaka** (`Pengaturan & Tema`).
   - Tersimpan otomatis ke tabel `settings` dengan kunci `app_theme_mode`, serta menyesuaikan seluruh header, panel split detail, dialog metadata, editor metadata, dan bottom sheet.

### B. Pemindaian Lokal, Parser & Database
1. **In-Place Scanning (`LibraryScanner`)**:
   - Memindai direktori lokal atau file tunggal (`EPUB`, `PDF`, `CBZ`, `CBR`) langsung di tempat tanpa menduplikasi file buku ke folder internal aplikasi.
   - File berukuran identik dilewati (`skipped`), sedangkan cover yang diekstrak disimpan dengan path berversi di folder support aplikasi sambil membersihkan cache gambar lama (`BookRepository.saveCoverBytes`).
2. **Database SQLite (`DatabaseHelper`, `BookRepository`)**:
   - Menyimpan entitas `books`, `bookmarks` (relasi cascade), `scan_folders`, dan `settings` (`view_mode`, `shelf_style`, `app_theme_mode`, `comicvine_api_key`, `google_books_api_key`, serta pengaturan reader).

### C. Auto-Metadata Engine (Playnite-Style) & Editor Manual
- **Multi-Source Scraper (`MetadataScraperManager`)**:
  - Buku/dokumen umum (`EPUB`/`PDF`): `GoodreadsProvider`, `GoogleBooksProvider`, `OpenLibraryProvider`, `WikipediaProvider`.
  - Komik/manga (`CBZ`/`CBR`): `AniListProvider`, `ComicVineProvider`, `GoogleBooksProvider`, `WikipediaProvider`.
  - **Wikipedia Provider & Anti-Truncation**:
    - Menggunakan MediaWiki Action API (`id.wikipedia.org` dengan fallback `en.wikipedia.org`) tanpa perlu API key berbayar.
    - Otomatis membersihkan tag rujukan artikel (seperti `[1]`, `[rujukan?]`, `[catatan 1]`) dan mengekstrak penulis, penerbit, tahun terbit, genre, serta gambar sampul infobox.
    - **Penyembuh Sinopsis Terpotong**: Pada `enrichCandidate`, jika sinopsis dari Google Books/Open Library/Goodreads kosong atau terpotong (diakhiri tanda elipsis `...`, `…`, atau teaser pendek), engine otomatis mengambil sinopsis lengkap dari Wikipedia.
  - Mendukung opsi *Semua Sumber*, pencarian via ISBN yang diekstrak otomatis dari kueri/metadata, peringatan batas kuota Google Books `429/403`, serta fallback pengayaan sinopsis antar sumber (`enrichCandidate`).
- **Custom Editor & Field Locks (`MetadataEditorDialog`)**:
  - Mengedit Judul, Penulis, Penerbit, Tahun Rilis, ISBN, Arah Baca (`LTR`/`RTL`), Genre, Sinopsis, dan mengganti cover dari file gambar atau URL.
  - Dilengkapi tombol cepat **"Lengkapi Sinopsis via Wikipedia"** untuk mengisi atau mengganti sinopsis yang terpotong hanya dengan satu ketukan.
  - Setiap field (termasuk cover) memiliki ikon gembok (`lockedFields` / `isCustomCover`) agar tidak tertimpa saat scan ulang atau auto-download metadata.

### D. Engine Reader & Fisika 3D Page Curl (FlipHTML5 & SideBooks Standard)
1. **Navigasi & Tampilan Buku Fisik (`PageCurlReader`, `ReaderScreen`)**:
   - **Hasil Reverse Engineering SideBooks (`sidebooks-2-91-0.apk`)**:
     - Telah dibongkar dan dianalisis mesin internal SideBooks v2.91.0 (`jp.co.tokyo_ip.SideBooks` / Tatsumi System):
       - Menggunakan pipeline OpenGL ES `GLSurfaceView` (`CurlView`), `CurlRenderer`, dan `CurlMesh` dengan pembagian mesh 30 subdivisi vertikal (`const/16 v1, #int 30`).
       - Memproyeksikan transformasi silindris (*cylindrical arc projection*) berbasis titik sentuh jari (`b.b(PointF curlPos, double angle, double radius)`) dengan tekstur depan (`c: FloatBuffer`) dan tekstur belakang yang dibalik secara horizontal (`d: FloatBuffer`).
     - **Penerapan Prinsip SideBooks pada My Library**:
       - **Mode Sampul Halaman 1 (`HaveCover` vs `Non-Cover`)**:
         - *Solo* (`haveCover = true`): Halaman 1 tampil tunggal di tengah sebagai sampul depan buku tertutup; pembalikan pertama membuka ke spread halaman 2 & 3.
         - *Ganda* (`haveCover = false`): Halaman 1 dan 2 langsung dipasangkan berdampingan sejak spread pertama untuk buku/dokumen tanpa sampul terpisah.
       - **Pengaturan Celah Punggung (`SpineInterval`)**:
         - *Rapat* (`0 px` / `Non-Intervals`): Kedua halaman menempel rapat pada lipatan tengah buku.
         - *Kecil* (`10 px` / `SmallIntervals`): Celah halus 10 px di tengah jilidan.
         - *Lebar* (`24 px` / `WideIntervals`): Celah 24 px yang memisahkan kedua halaman dan mengekspos latar belakang meja (*desk background*), menonjolkan bentuk lembaran fisik terpisah.
       - Pengaturan ini dapat diubah langsung melalui panel pengaturan reader (*Tampilan & Kenyamanan Baca*) dan tersimpan permanen di database SQLite (`reader_have_cover` & `reader_spine_interval`).
   - **FlipHTML5 Diagonal Corner-Peel & Arch Bending Physics**:
     - Mengadopsi teknologi pembalikan buku fisik ala FlipHTML5 & StPageFlip: kertas tidak membalik kaku seperti pelat logam, melainkan menekuk secara diagonal dari sudut (*perpendicular bisector math*).
     - **Responsif terhadap Titik Sentuh/Seret (`tipY`)**: Sentuhan atau seretan di sudut kanan bawah (`tipY > 0.5`) menghasilkan lipatan diagonal tajam ke arah atas-dalam; sentuhan di sudut kanan atas (`tipY < 0.5`) menghasilkan lipatan ke arah bawah-dalam.
     - **Lengkungan Kertas Alami (*Quadratic Bézier Contour*)**: Garis lipatan melengkung luwes ke arah luar (*midpoint arch*) menirukan elastisitas kertas yang melengkung saat ditarik.
   - **Efek Pencahayaan Silindris 3D (3D Cylindrical Roll & Dynamic Lighting)**:
     - **5-Stop Cylindrical Shading**: Bayangan lipatan dalam (*deep crease shadow*), punggung pantulan cahaya specular (*ambient highlight ridge*), warna badan kertas alami, dan bayangan gulungan belakang (*roll shadow*).
     - **Bayangan Jatuh Dinamis (*Under-Curl Drop Shadow*)**: Bayangan lembut yang jatuh ke halaman di bawahnya mengikuti ketinggian lengkungan kertas ($\propto \sin(p \cdot \pi)$).
     - **Garis Fisik Ketebalan Kertas (*Paper Thickness Rim*)**: Guratan ganda garis tepi 1.0 px bayangan dan 0.5 px highlight putih di sepanjang kontur gulungan kertas.
   - **Struktur Blok Buku Fisik (Physical Book Block)**:
     - **Ketebalan Tumpukan Kertas Luar (*Fore-Edge Stacked Pages*)**: Di tepi luar kiri dan kanan buku, terdapat guratan tumpukan lembaran halaman (`_BookForeEdgePainter`) yang ketebalannya beradaptasi dinamis dengan rasio halaman yang sudah/belum dibaca.
     - **Lekukan Kedalaman Punggung Buku (*Gutter Curvature Ambient Occlusion*)**: Kedua halaman memiliki gradien gelap halus (`_GutterCurvaturePainter`) di sepanjang batas lipatan dalam menuju jilidan tengah, menciptakan kedalaman optik seperti buku cetak asli.
     - **Garis Jahitan / Lem Punggung 3D (`_buildSpineCrease`)**: Garis tengah jilidan dengan kombinasi bayangan tengah 2 px dan sepasang pantulan cahaya halus di sisi kiri-kanannya.
   - **Leaf-Based Physical Page Turn**:
     - **Fase 1 (0.0 – 0.5)**: Halaman seberang **tetap 100% diam dan terbaca**, sementara sehelai kertas aktif melengkung menuju punggung tengah.
     - **Fase 2 (0.5 – 1.0)**: Kertas aktif menyeberangi jilidan dan mendarat mulus ke sisi berlawanan.
   - **Mode Landscape (Dual Spread, lebar >= 680 px)**:
     - **Halaman 1 (Sampul)** tampil tunggal atau ganda sesuai opsi `haveCover`.
     - **Halaman isi** tampil berpasangan rapat atau berjarak sesuai opsi `spineInterval` baik pada arah baca `LTR` maupun manga `RTL`.
   - **Mode Portrait**: Tampil 1 halaman penuh dengan efek ketebalan tepi buku dan animasi lipatan sudut diagonal FlipHTML5.
2. **Dukungan Format**:
   - **EPUB**: `EpubPaginator` menyinkronkan `DefaultTextStyle`, `TextScaler`, ukuran font (`13–28 pt`), tinggi baris (`1.2–2.0`), margin (`16–56 px`), dan perataan `justify` pada paragraf isi tanpa teks terpotong/overflow.
   - **PDF**: Render serial melalui `pdfx` dengan cache LRU 10 halaman dan prefetch halaman sekitar.
   - **CBZ / CBR**: Ekstraksi halaman arsip ZIP/RAR dengan urutan natural halaman.
3. **Tema Kertas & Utilitas Reader (`ReaderPaletteMode`, `ReaderSettingsPanel`, `ReaderNavigationSheet`)**:
   - 5 tema kertas: **Paper White**, **Sepia**, **Gelap (`Asli`)**, **Dark (`Invert`)**, dan **AMOLED (`Invert`)**.
   - Tema `ReaderPaletteMode.darkOriginal` (`Gelap / Asli`) memberi latar belakang baca gelap (`#181B21`) dengan `invertPdf: false` sehingga warna file PDF tetap asli tanpa diinversi.
   - Pengaturan reader (`reader_palette`, `reader_font_size`, `reader_line_height`, `reader_margin`, `reader_brightness`, `reader_have_cover`, `reader_spine_interval`) tersimpan otomatis ke SQLite, dilengkapi kontrol kecerahan layar, slider progres halaman, Bookmark, dan Daftar Isi (TOC).

### E. Integrasi "Open With" dari File Manager Eksternal (Strict Ebook-Only)
1. **Pendaftaran Intent Filter Android Khusus Ebook (`AndroidManifest.xml`)**:
   - Mendukung intent `android.intent.action.VIEW` dengan kategori `DEFAULT` dan `BROWSABLE`.
   - **Anti-Intersepsi File Non-Ebook (XAPK / APK / ZIP / RAR)**:
     - Menghapus MIME type generik `application/octet-stream`, `application/zip`, `application/rar`, dan `*/*` yang sebelumnya membuat sistem Android mencocokkan My Library untuk paket installer (seperti `.xapk` dan `.apk`).
     - Hanya mendaftarkan MIME type resmi format buku & komik:
       - PDF: `application/pdf`
       - EPUB: `application/epub+zip`
       - CBZ: `application/x-cbz`, `application/vnd.comicbook+zip`
       - CBR: `application/x-cbr`, `application/vnd.comicbook-rar`
     - Serta pencocokan ekstensi file yang ketat (`.pdf`, `.epub`, `.cbz`, `.cbr`).
2. **Validasi Ekstensi Ketat Native Android (`MainActivity.kt`)**:
   - Menambahkan guard `isSupportedEbook(...)` (`SUPPORTED_EXTENSIONS = {"pdf", "epub", "cbz", "cbr"}`).
   - Menolak secara langsung (*early return null*) file apa pun yang memiliki ekstensi di luar format buku, sehingga aplikasi installer atau file binary lain tidak akan diproses.
   - Tetap menangani file ebook valid dari skema `file://` dan `content://` (Scoped Storage / Downloads / DocumentsProvider / Google Drive) dengan streaming aman ke cache aplikasi.
3. **Penyelarasan Reader & Database Lokal (`ExternalFileService.dart`)**:
   - `ExternalFileService.prepareBookForPath` memvalidasi `BookFormat.fromExtension(ext)`. Jika file bukan ebook (`null`), operasi dihentikan (*no-op*).
   - Buku yang valid otomatis diimpor ke SQLite `BookRepository` dan langsung dibuka di reader 3D.
   - Saat pembaca menekan kembali (*Back*), buku tersebut sudah tersimpan rapi di rak pustaka.

---

## 4. Verifikasi & Pengujian Terakhir

Hasil pengecekan terakhir pada kode sumber versi beta (`1.0.0-beta.7`):
- **Static Analysis (`flutter analyze`)**: `No issues found!`
- **Automated Test Suite (`flutter test -j 1 -r expanded`)**: **28/28 tes lolos** (0 gagal, 0 dilewati):
  - **14 tes widget (`test/widget_test.dart`)**: tampilan Bookshelf/Grid/Split Detail, PageCurlReader sampul tunggal + spread rapat tengah (`LTR` & `RTL`), isolasi pembalikan sehelai daun kertas fisik di atas jilidan buku tengah, dukungan SideBooks `haveCover: false` & `spineInterval: 24.0`, kontrol segmented `ReaderSettingsPanel` (Sampul Solo/Ganda, Celah Punggung Rapat/Kecil/Lebar), persistensi pengaturan & EPUB bebas overflow, rasio cover dinamis anti-crop, 5 preset `ShelfStyle`, header minimalis & filter modal, `ReaderPaletteMode.darkOriginal`, jangkar atas `MasterDetailView` pada tema gelap & terang, serta pergantian + persistensi `AppThemeMode`.
  - **14 tes inti (`test/library_core_test.dart`)**: `FilenameCleaner` (judul & ISBN), SQLite/Repository CRUD & settings, parser EPUB/CBZ + paginasi bebas overflow, in-place scanner, multi-source `MetadataScraperManager` (termasuk WikipediaProvider parsing, anti-truncation enrichment, warning 429 & disambiguasi), serta pengujian `ExternalFileService` (`getInitialFile`, `prepareBookForPath`, dan penolakan file non-ebook seperti `.xapk`).
- **Pengujian Nyata di Emulator Tablet (`emulator-5554`)**:
  - File PDF (`TereLiye-KometMinor.pdf`) dibuka langsung dari aplikasi Android Files (`com.google.android.documentsui`).
  - Sistem Android menampilkan dialog "Open with My Library", membukanya langsung ke reader 3D, dan menyimpannya ke rak buku pustaka.
- **APK Release Beta 7**:
  - Kompilasi `flutter build apk --release --build-name=1.0.0-beta.7 --build-number=7` sukses (`build/app/outputs/flutter-apk/my-library-v1.0.0-beta.7.apk`, ukuran `65.4MB`).
  - Salinan otomatis tersimpan di folder unduhan pengguna: `~/Downloads/my-library-v1.0.0-beta.7.apk`.

---

## 5. Rencana Pengembangan Berikutnya (Pasca-Beta)

- Menambahkan keystore release khusus pada `android/app/build.gradle.kts` apabila aplikasi akan didistribusikan ke publik/Play Store.
- Menambahkan dukungan pinch-to-zoom / double-tap zoom pada halaman PDF dan komik resolusi tinggi.
- Menambahkan pelacakan progres baca & pencadangan/ekspor-impor database pustaka (`books`, `bookmarks`, `settings`) antar perangkat.
