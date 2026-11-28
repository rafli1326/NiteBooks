# Spesifikasi Desain & Rencana Pengembangan: Tablet Ebook Manager

Aplikasi Ebook Manager tablet modern yang menggabungkan estetika perpustakaan fisik (skeuomorfik) dengan fungsionalitas pengorganisasian metadata pintar ala **Playnite**, serta pengalaman membaca imersif dengan animasi membalik halaman (3D page curl).

---

## 1. Ringkasan Kebutuhan & Keputusan Desain

| Dimensi | Keputusan Arsitektur | Keterangan |
| :--- | :--- | :--- |
| **Framework & Platform** | **Flutter (Dart)** | Performa rendering 60/120 FPS mulus di tablet (Android/iOS), dukungan kanvas kustom untuk efek 3D curl |
| **Format File** | **EPUB, PDF, CBZ, CBR** | Mencakup novel/buku teks reflowable, dokumen visual, serta komik/manga |
| **Manajemen File** | **In-Place Folder Scanning** | Memindai direktori lokal/MicroSD tanpa duplikasi file; index disimpan di SQLite |
| **Auto-Metadata Engine** | **Multi-Source Modular** | Scraper Google Books & Open Library (buku umum), AniList & ComicVine (komik/manga) |
| **Custom Metadata** | **Standar + Custom Cover** | Judul, Penulis, Penerbit, Tahun, Sinopsis, Genre + ganti cover kustom dari galeri/URL |
| **Tampilan Library** | **Hybrid 3-Mode View** | 1. Rak Buku Skeuomorfik (kayu/modern + ketebalan dinamis)<br>2. Modern Poster Grid<br>3. Split Master-Detail dengan Hero Banner |
| **Pengalaman Membaca** | **3D Page Curl Physics** | Mengikuti tarikan jari; Dual-page spread di Landscape, Single-page di Portrait; LTR & RTL |
| **Reader Utilities** | **Esensial Tablet** | Bookmark, Daftar Isi (TOC), Tema (Sepia/Dark/Paper/Amoled), Font/Spacing (EPUB), Slider Brightness |

---

## 2. Arsitektur Sistem

```mermaid
flowchart TD
    subgraph UI_Layer["Presentation Layer (Flutter)"]
        BL["Bookshelf View (Skeuomorphic)"]
        GV["Grid Poster View"]
        DV["Master-Detail Hero View"]
        Reader["3D Page Curl Reader (LTR/RTL)"]
        MetaEditor["Metadata & Cover Editor"]
    end

    subgraph Core_Engine["Core Engines"]
        Scanner["Storage Scanner (In-Place)"]
        Parser["Document Parsers (EPUB/PDF/Archive)"]
        ScraperMgr["Metadata Scraper Manager"]
        CacheMgr["Image & Asset Cache"]
    end

    subgraph Scraper_Sources["Metadata Providers"]
        GB["Google Books API"]
        OL["Open Library API"]
        AL["AniList GraphQL"]
        CV["ComicVine API"]
    end

    subgraph Data_Layer["Data & Persistence"]
        DB[(Local SQLite DB)]
        Storage[(Local / MicroSD Files)]
    end

    Storage --> Scanner
    Scanner --> Parser
    Parser --> DB
    ScraperMgr --> Scraper_Sources
    ScraperMgr --> DB
    DB --> BL & GV & DV
    Storage --> Reader
    DB --> Reader
    MetaEditor --> DB
    CacheMgr --> BL & GV & DV
```

---

## 3. Komponen Utama & Detail Teknis

### A. Tampilan Rak Buku & Koleksi (Bookshelf & Custom Views)
1. **Mode Rak Buku Realistis (Skeuomorfik):**
   - Latar belakang tekstur kayu atau rak minimalis (dapat dikustomisasi warnanya).
   - Ketebalan punggung buku (spine) dan visual tepi halaman (paper edge) dihitung dinamis berdasarkan estimasi/jumlah halaman buku (`pageCount`).
   - Tampilan cover depan saat buku ditarik atau diposisikan miring (*tilted perspective*).
2. **Mode Poster Grid Modern:**
   - Aspect ratio cover seragam (2:3) dengan judul, progress membaca (persentase), dan format badge (EPUB / PDF / CBZ).
   - Slider ukuran thumbnail yang nyaman untuk ukuran layar tablet 8–13 inci.
3. **Mode Split Master-Detail:**
   - Panel kiri: Daftar buku dengan sorting (Judul, Penulis, Terakhir Dibaca).
   - Panel kanan: Hero banner dengan sinopsis lengkap, metadata chip (Genre, Tahun, Penerbit), tombol "Mulai Membaca", dan aksi edit metadata.

---

### B. Auto Metadata Downloader (Ala Playnite) & Custom Editor
1. **Alur Deteksi & Pencocokan:**
   - Ekstrak ISBN dari EPUB metadata jika tersedia. Jika tidak ada, parsing nama file (pembersihan regex: menghilangkan resolusi, tahun rilis, atau string ekstra).
   - Lakukan kueri paralel ke Google Books API & Open Library (atau AniList/ComicVine untuk file CBZ/CBR).
   - **Dialog Konfirmasi Ambigu:** Jika terdapat lebih dari 1 hasil dengan kemiripan tinggi, munculkan modal perbandingan cover & judul untuk dipilih oleh pengguna (identik dengan Playnite).
2. **Kustomisasi Metadata:**
   - Pengguna dapat mengunci (*lock*) field tertentu agar tidak tertimpa saat scan ulang.
   - Fitur **Custom Cover Picker**: memilih gambar dari penyimpanan internal, kamera, atau memasukkan tautan gambar.

---

### C. Engine Reader & 3D Page Curl
1. **Adaptasi Layar Tablet:**
   - **Landscape:** Mode 2-halaman (Dual-page spread) dengan efek lipatan tengah (gutter shadow) menyerupai buku fisik terbuka.
   - **Portrait:** Mode 1-halaman tunggal yang memaksimalkan ukuran teks dan keterbacaan.
2. **Fisika Membalik Halaman:**
   - Menggunakan mesh canvas deformation / shader yang merespons drag jari secara real-time.
   - Mendukung gesture cepat (swipe ringan untuk flip otomatis) dan tarikan bertahap (dapat mengintip halaman berikutnya sebelum dilepas).
3. **Dukungan Format & Arah Baca:**
   - **LTR (Left-to-Right):** Untuk novel/EPUB umum dan buku barat.
   - **RTL (Right-to-Left):** Untuk Manga (CBZ/CBR/EPUB).
4. **Fitur Esensial:**
   - Navigasi Daftar Isi (TOC) & lompat halaman via visual slider.
   - Bookmark cepat di pojok atas halaman.
   - Palet Tema: *Day (Paper White)*, *Sepia (Eye-care)*, *Dark*, dan *AMOLED Pure Black*.
   - Slider ukuran font, line height, dan margin khusus format EPUB.

---

## 4. Struktur Database Lokal (SQLite)

```sql
CREATE TABLE books (
    id TEXT PRIMARY KEY,
    file_path TEXT NOT NULL UNIQUE,
    file_format TEXT NOT NULL, -- 'epub', 'pdf', 'cbz', 'cbr'
    file_size INTEGER NOT NULL,
    title TEXT NOT NULL,
    author TEXT,
    publisher TEXT,
    release_year INTEGER,
    synopsis TEXT,
    genres TEXT, -- JSON array string
    isbn TEXT,
    page_count INTEGER DEFAULT 0,
    current_page INTEGER DEFAULT 0,
    cover_image_path TEXT,
    is_custom_cover INTEGER DEFAULT 0,
    reading_direction TEXT DEFAULT 'ltr', -- 'ltr' or 'rtl'
    last_read_at DATETIME,
    created_at DATETIME DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE bookmarks (
    id TEXT PRIMARY KEY,
    book_id TEXT NOT NULL REFERENCES books(id) ON DELETE CASCADE,
    page_number INTEGER NOT NULL,
    note TEXT,
    created_at DATETIME DEFAULT CURRENT_TIMESTAMP
);
```

---

## 5. Rencana Tahapan Implementasi (Roadmap)

### Fase 1: Setup Proyek & Fondasi Data
- Inisialisasi proyek Flutter (Android/Tablet focus).
- Setup layer SQLite (`drift` / `sqflite`) & service file scanner lokal.
- Parser dasar untuk membaca metadata bawaan EPUB, PDF, CBZ/CBR.

### Fase 2: Tampilan Koleksi (Bookshelf & Views)
- Implementasi Mode Rak Buku Skeuomorfik (ketebalan buku dinamis, spine, tekstur rak).
- Implementasi Mode Grid Poster & Split Master-Detail dengan Hero banner.
- Sistem sorting, filtering (berdasarkan genre/format), dan search lokal.

### Fase 3: Auto & Custom Metadata Engine (Playnite-style)
- Integrasi Google Books API & Open Library.
- Integrasi AniList/ComicVine untuk komik/manga.
- Dialog pemilihan hasil pencarian (jika ambigu).
- Halaman edit metadata & custom cover picker (galeri/URL).

### Fase 4: Engine Reader & 3D Page Curl
- Implementasi canvas 3D page curl physics (drag jari, dual-page landscape, single-page portrait).
- Render pipeline: EPUB reflowable engine, PDF rasterizer, CBZ image stream.
- Mode baca LTR & RTL (Manga).
- Menu reader esensial: Tema warna (Sepia/Dark/dll), slider font, TOC, dan bookmark.

### Fase 5: Polish & Optimasi Tablet
- Optimasi performa memori untuk file komik/PDF berukuran besar.
- Gesture smoothness dan responsiveness pada orientasi tablet.

