# WIREFRAME — Lensetek Edge AI Studio (Desktop)

Peta layar & alur UI aplikasi desktop berdasarkan implementasi `lib/` per **17 Des 2026**.
Semua layar memakai satu tema gelap Material 3 (`buildLensetekTheme`, seed `#19C37D`,
scaffold `#0F1316`, surface `#151A1E`, surfaceContainerHighest `#232A2F`). Teks UI
berbahasa Indonesia; bahasa system prompt agent bisa ID/EN.

Sumber acuan utama:
- `lib/main.dart`, `lib/app.dart` — bootstrap, `MaterialApp`, `HomeShell`, `NavigationRail`,
  `IndexedStack`, `AppLifecycleListener`
- `lib/features/chat/chat_screen.dart` + `chat_controller.dart`
- `lib/features/models/models_screen.dart`
- `lib/features/settings/settings_screen.dart`
- `lib/core/app_core.dart`, `lib/core/engine/*`, `lib/core/agent/*`, `lib/core/settings/settings_store.dart`,
  `lib/ui/theme.dart`
- `windows/runner/main.cpp` — judul jendela, `Create(1200×760 @ 40,40)`, `FitToWorkArea` (92% area kerja)

---

## 0. Peta Navigasi

Tidak ada routing bernama dan tidak ada `Navigator.push` layar. Navigasi utama hanya
`IndexedStack` 3 tab di `HomeShell` (state tiap tab dipertahankan). Semua UI sekunder
berupa `showDialog` HITL, dialog picker OS (`file_selector`), dan SnackBar.

```
┌────────────────────────────────────────────────────────────────────────────┐
│ Window native OS · title "Lensetek Edge AI Studio"             [_] [□] [X] │
├───────────────┬────────────────────────────────────────────────────────────┤
│ [*] LENSETEK  │  IndexedStack (state tiap tab dipertahankan)               │
│               │                                                            │
│ ▸ Chat        │  0  ChatScreen         (§2)                                │
│   Models      │  1  ModelsScreen       (§3)                                │
│   Settings    │  2  SettingsScreen     (§4)                                │
│               │                                                            │
│               │  Rail extended bila lebar jendela ≥ 1100 logical px        │
└───────────────┴────────────────────────────────────────────────────────────┘
```

| Pemicu | Aksi | Efek |
|---|---|---|
| Rail `Chat` / `Models` / `Settings` | klik | `_index` 0 / 1 / 2 pada `IndexedStack` |
| Chat `Start engine` | klik | `core.startEngine()` → `engine.ensureStarted()` |
| Chat `Restart` / `Hentikan engine` (hanya READY) | klik | `core.restartEngine()` / `core.stopEngine()` |
| Chat `Percakapan baru` | klik (nonaktif saat chat sibuk) | `chat.clear()` — entri + riwayat dihapus |
| Chip saran (state kosong) | klik | isi composer lalu `_send()` |
| `Kirim` / `Stop` | klik, atau Enter di composer | `chat.send(text)` / `chat.stop()` |
| Dialog HITL `Setuju` / `Tolak` | klik | hasil `true` / `false` ke tool |
| Models `Start engine` / `Restart` / `Stop` | klik | start / restart / stop engine |
| Models `Tambah .gguf` | klik | `openFile(.gguf)` → `selectModel()` + `refreshModels()` |
| Models `Pindai ulang` (ikon `sync`) | klik | `core.refreshModels()` |
| Models `Pilih…` (binary) | klik | `openFile(.exe)` → simpan `engineBinary` |
| Models `Simpan` / `Simpan & restart engine` | klik | simpan parameter / + `restartEngine()` |
| Models ikon `Buka folder` | klik | `explorer` (Win) / `open` (macOS) / `xdg-open` (Linux) |
| Settings `Buka` / `Ganti folder` | klik | buka workspace di file manager / `getDirectoryPath()` → simpan `workspacePath` |
| Settings `Reset percakapan` | klik (nonaktif saat sibuk) | `chat.clear()` |

**Tidak ada di desktop ini** (layar mobile tidak punya padanan): Onboarding, Scribe,
Coach/Translator, Vault/Study/Blackout, bottom sheet Model Hub, Desktop Pairing,
Voice Companion, ActiveMicBar, notifikasi lokal, dan tombol back.

---

## 1. Window Shell — `HomeShell` & chrome jendela

```
┌───────────────────────────────────┐  ┌─────────────────────────────────────┐
│ [*] LENSETEK                      │  │ [*]                                 │
│                                   │  │ Chat                                │
│ ▸ Chat                            │  │ Models                              │
│   Models                          │  │ Settings                            │
│   Settings                        │  │                                     │
│                                   │  │ (compact, < 1100 px)                │
│ (extended, ≥ 1100 px)             │  └─────────────────────────────────────┘
└───────────────────────────────────┘
```

| Elemen | Implementasi |
|---|---|
| Title bar | Native OS; judul `Lensetek Edge AI Studio` (`MaterialApp.title` + `windows/runner/main.cpp`) |
| Ukuran jendela | `Create(1200×760, origin 40,40)` lalu `FitToWorkArea`: **92% area kerja**, terpusat, `SetWindowPos` dalam piksel fisik |
| Rail | `NavigationRail`; background `surface`, indikator `primary` 18%, ikon/label terpilih `primary`, label terpilih w600 |
| Destinasi | `Chat` (`forum_outlined`/`forum`) · `Models` (`memory_outlined`/`memory`) · `Settings` (`tune_outlined`/`tune`) |
| Rail extended | lebar jendela ≥ 1100 logical px → `extended: true`, `minExtendedWidth: 190`, `labelType: none`, brand ikon + teks `LENSETEK` |
| Rail compact | lebar < 1100 px → `labelType: all`, label di bawah ikon, brand hanya ikon |
| Brand mark | kotak gradien `#19C37D → #2F80ED`, 34×34, radius 10, ikon `bolt` hitam, teks `LENSETEK` (w800, letter-spacing 1.2) |
| Pembatas | `VerticalDivider(width: 1)` |
| Konten | `Expanded` → `IndexedStack` [ChatScreen, ModelsScreen, SettingsScreen] |
| Tutup jendela | `AppLifecycleListener.onExitRequested` → `core.shutdown()` → `engine.dispose()` (stop proses + tutup stream) |
| Tray / menu global / shortcut global / drag-drop / multi-window / single-instance | **tidak ada** (input khusus hanya Enter di composer) |

---

## 2. Tab 0 — `ChatScreen`

Struktur: `Column` = `_Header` · `Expanded` (state kosong atau `ListView` percakapan) · `_Composer`.

### 2.1 Header (keadaan engine)

Di UI, header adalah satu `Row`: pill status · gap 14 · `Expanded` nama model + subjudul ·
chip metrik (bila ada) · gap 10 · spinner 16 px (hanya saat engine `starting`/`stopping`) ·
`IconButton` *Percakapan baru* · lalu `IconButton` Restart + Hentikan (saat READY) atau
tombol `Start engine` (selain READY). Diagram memecahnya jadi beberapa baris agar muat.

```
┌────────────────────────────────────────────────────────────────────────────┐
│ [● READY]  lensetek-edge-loop-3b-q4_k_m.gguf      [clear] [restart] [stop] │
│            llama-server :8081 · workspace C:\Users\khair\Documents\Len…    │
│            [TTFT 930 ms  total 4.2 s]                                      │
└────────────────────────────────────────────────────────────────────────────┘
```

```
┌────────────────────────────────────────────────────────────────────────────┐
│ [● STOPPED]  lensetek-edge-loop-3b-q4_k_m.gguf    [clear] [ Start engine ] │
│              Engine belum berjalan                                         │
├────────────────────────────────────────────────────────────────────────────┤
│ [● ERROR]  lensetek-edge-loop-3b-q4_k_m.gguf      [clear] [ Start engine ] │
│            llama-server berhenti (exit 1). Lihat log engine.               │
├────────────────────────────────────────────────────────────────────────────┤
│ [● STARTING]  lensetek-edge-loop-3b-q4_k_m.gguf   [clear] [ Start engine ] │
│               Menjalankan llama-server…                                    │
└────────────────────────────────────────────────────────────────────────────┘
```

- **Pill** (`_StatusPill`, khusus header): dot 8 px + label uppercase 11 px w700; background
  warna 14%, border 50%. `READY` hijau `#19C37D` · `STARTING`/`STOPPING` kuning `#F2C94C` ·
  `ERROR` merah `#EB5757` · `STOPPED` abu `#8A949C`.
- **Nama model**: `basename(modelPath)` 1 baris ellipsis w600; kosong → `Belum ada model dipilih`.
- **Subjudul** 12 px: saat READY `llama-server :<port> · workspace <shortPath maks 48>`;
  selain READY `status.message` bila tidak kosong, jika kosong `Engine belum berjalan`.
- **Chip metrik** (`_MetricChip`, ikon `speed` 14 px + teks Consolas 11,5): muncul bila
  `lastFirstToken != null` → `TTFT <N> ms`; nilai `total <X.X> s` (desimal titik, mis. `4.2 s`)
  baru ditambahkan setelah giliran selesai (`lastTurn != null`). Selama streaming hanya TTFT.
- **Tombol kanan**: `[clear]` = `IconButton` `delete_sweep_outlined` tooltip `Percakapan baru`,
  **selalu ada** dan nonaktif saat `chat.busy`. Saat READY: `[restart]` = `refresh` tooltip
  `Restart engine`, `[stop]` = `power_settings_new` tooltip `Hentikan engine` (keduanya tidak
  dinonaktifkan saat chat sibuk). Selain READY: `FilledButton.tonalIcon` ikon `play_arrow`
  label `Start engine`, nonaktif saat status engine sibuk (`starting`/`stopping`).
- **Spinner header** 16 px di antara chip dan `[clear]` hanya muncul saat status engine
  `starting`/`stopping` — **bukan** saat agent streaming.

### 2.2 State kosong (`_EmptyState`) & composer

`_EmptyState` tampil selama `chat.entries.isEmpty`.

```
┌────────────────────────────────────────────────────────────────────────────┐
│ [● READY]  lensetek-edge-loop-3b-q4_k_m.gguf      [clear] [restart] [stop] │
│            llama-server :8081 · workspace C:\Users\khair\Documents\Len…    │
│            [TTFT 930 ms  total 4.2 s]                                      │
├────────────────────────────────────────────────────────────────────────────┤
│                                                                            │
│                                ┌──────────┐                                │
│                                │  (bolt)  │                                │
│                                └──────────┘                                │
│                          Lensetek Edge AI Studio                           │
│                    100% lokal · model 3B · tanpa cloud                     │
│               Model aktif: lensetek-edge-loop-3b-q4_k_m.gguf               │
│                                                                            │
│      [ Halo! Perkenalkan dirimu… ]   [ List isi workspace saat ini. ]      │
│               [ Buat file catatan.md … ]      [ 1 + 15 = ? ]               │
│                                                                            │
├────────────────────────────────────────────────────────────────────────────┤
│ ┌────────────────────────────────────────────────────────┐                 │
│ │ Tanya apa saja, atau minta agent mengubah file         │  [ Kirim ]      │
│ │ di workspace                                           │                 │
│ └────────────────────────────────────────────────────────┘                 │
│ [kbd] Enter untuk kirim · aksi tulis/hapus/command meminta persetujuan     │
└────────────────────────────────────────────────────────────────────────────┘
```

- Logo 64×64 gradien radius 18 + ikon `bolt` 34 px; konten `Center` → `SingleChildScrollView`
  padding 32 → `ConstrainedBox(maxWidth: 760)`. Judul `Lensetek Edge AI Studio`
  (`headlineSmall` w700), subjudul `100% lokal · model 3B · tanpa cloud`, baris model
  `Model aktif: <nama>` atau `Belum ada model — buka tab Models`.
- 4 `ActionChip` dalam `Wrap` (spacing/runSpacing 10, alignment center), teks persis:
  1. `Halo! Perkenalkan dirimu dalam 2 kalimat.`
  2. `List isi workspace saat ini.`
  3. `Buat file catatan.md berisi ringkasan 3 poin tentang edge AI.`
  4. `1 + 15 = ?`
  Klik chip → isi `_input` dengan teks chip lalu `_send()`.
- **Composer** (`_Composer`, juga dipakai saat percakapan aktif): container `surface` dengan
  border atas, padding (20,12,20,16), isi `Center` → `ConstrainedBox(maxWidth: 1000)`:
  - `Row`: `TextField` (`Expanded`, `enabled: !chat.busy`, `textInputAction.send`,
    `onSubmitted` → `_send()`); hint saat sibuk `Agent sedang bekerja…`, saat idle
    `Tanya apa saja, atau minta agent mengubah file di workspace`.
  - Tombol: saat sibuk `FilledButton.icon` background `error` ikon `stop` label `Stop` →
    `chat.stop()`; saat idle `FilledButton.icon` ikon `send` label `Kirim`, nonaktif bila
    `canSend == false` (`!busy && modelPath.isNotEmpty`).
  - Baris bantuan (ikon `keyboard` 13 px): kiri = `Enter untuk kirim · aksi tulis/hapus/command
    meminta persetujuan` bila `canSend`; bila model belum dipilih `Pilih model GGUF di tab
    Models untuk mulai`; bila sibuk `Streaming…`. Kanan (hanya saat sibuk): `membatalkan…`.

### 2.3 Percakapan aktif (streaming + kartu tool)

```
┌────────────────────────────────────────────────────────────────────────────┐
│ [● READY]  lensetek-edge-loop-3b-q4_k_m.gguf      [clear] [restart] [stop] │
│            llama-server :8081 · workspace C:\Users\khair\Documents\Len…    │
│            [TTFT 930 ms]                                                   │
├────────────────────────────────────────────────────────────────────────────┤
│                           ┌──────────────────────────────────────────────┐ │
│                           │ Buat file halo.md berisi Halo dari Lensetek  │ │
│                           └──────────────────────────────────────────────┘ │
│       ┌──────────────────────────────────────────────────────────────────┐ │
│       │ [>_] write_or_edit_file                                     (ok) │ │
│       │ path: halo.md                                                    │ │
│       │ mode: write                                                      │ │
│       │ content: Halo dari Lensetek                                      │ │
│       │ ┌──────────────────────────────────────────────────────────────┐ │ │
│       │ │ OK: 18 karakter ditulis ke halo.md                           │ │ │
│       │ └──────────────────────────────────────────────────────────────┘ │ │
│       └──────────────────────────────────────────────────────────────────┘ │
│   [bolt] ┌───────────────────────────────────────────────────────────────┐ │
│          │ File halo.md sudah dibuat berisi "Halo dari Lensetek".        │ │
│          └───────────────────────────────────────────────────────────────┘ │
├────────────────────────────────────────────────────────────────────────────┤
│ ┌────────────────────────────────────────────────────────┐                 │
│ │ Agent sedang bekerja…                                  │  [ Stop ]       │
│ └────────────────────────────────────────────────────────┘                 │
│                                                                            │
│ [kbd] Streaming…                                              membatalkan… │
└────────────────────────────────────────────────────────────────────────────┘
```

- **Bubble pengguna** (kanan): `SelectableText`, background `primary` 16% + border `primary`
  35%, radius 14/14/14/4, padding 16×11, margin kiri 80.
- **Bubble asisten** (kiri): avatar 30×30 gradien radius 9 + `bolt` 18 px, `MarkdownBody`
  selectable (`p` line-height 1.55; blok kode `surfaceContainerHighest` radius 8; blockquote
  garis kiri `primary` 3 px). Kotak pada diagram hanya bingkai ilustrasi — di UI teks
  markdown tampil tanpa kartu. Bila `content` entri asisten kosong → spinner 14 px +
  `berpikir…` (muncul sesaat sebelum delta pertama / saat teks dibersihkan).
- **Kartu tool** (indentasi kiri 42, padding 12, bg `surface`, radius 10, border): baris judul
  ikon `terminal` 16 px + nama tool (w600 Consolas) + spinner 13 px selama `result == null`
  atau ikon `check_circle_outline` 16 px setelah hasil ada. Argumen `key: nilai` per baris;
  nilai di-`\n` (newline) → ` ↵ ` dan dipotong 120 karakter + `…`; seluruh teks argumen di-clip 400
  karakter. Hasil dalam kotak `surfaceContainerHighest` radius 8, tinggi maks. 240 px
  (scroll), `SelectableText` mono 12, di-clip 6000 karakter + `\n… (N karakter lagi)`.
- **Kartu error** (indentasi kiri 42, padding 12, radius 10, bg `errorContainer` 35%, border
  `error` 50%): ikon `error_outline` 18 px + `SelectableText` isi error. Dipakai untuk error
  engine/HTTP, penolakan tool, circuit breaker, dan `Batas langkah (N) tercapai…`:

```
      ┌──────────────────────────────────────────────────────────────────┐
      │ (!) Circuit breaker: tool call identik berulang.                 │
      │     Loop dihentikan.                                             │
      └──────────────────────────────────────────────────────────────────┘
```

- **Auto-scroll**: dijadwalkan setelah frame bila jumlah entri berubah atau `busy` berubah;
  `ListView` hanya di-`jumpTo(maxScrollExtent)` bila `maxScrollExtent - pixels < 260`.
- **Composer sibuk**: lihat §2.2 — `TextField` nonaktif dengan hint `Agent sedang bekerja…`,
  tombol merah `Stop`, footnote kiri `Streaming…`, kanan `membatalkan…`.

### 2.4 Batasan tab Chat

- Tidak ada tombol lampiran, mikrofon, pemilih model di composer, daftar sesi, atau
  fork/rename. Satu percakapan per aplikasi; hapus lewat `Percakapan baru` atau
  `Reset percakapan` di Settings.
- Riwayat konteks (`_history`, di memori): maks. 12 pesan (6 pasang), jawaban asisten
  dipotong 4000 karakter; hanya disimpan bila giliran tidak dibatalkan dan ada teks asisten
  (catatan bug pemilihan teks riwayat: lihat PRD §7).
- `Stop` memanggil `chat.stop()` → `engine.cancelActive()` (menutup `http.Client` aktif);
  pembatalan tidak menghasilkan kartu error. `_lastTurn` tetap diisi di `finally`.
- Selama streaming header hanya menampilkan `TTFT <N> ms`; setelah giliran selesai chip
  menampilkan keduanya, mis. `TTFT 930 ms  total 4.2 s`.

---

## 3. Tab 1 — `ModelsScreen` (Models & runtime)

`ListView` terpusat (`maxWidth: 1000`, padding 24): judul `Models & runtime`, subjudul
`Engine llama.cpp dijalankan sebagai proses lokal; model GGUF dimuat sesuai pilihan di bawah.`,
lalu 4 kartu (`Card` elevation 0, radius 14, border `outlineVariant` 35%, padding 18; jarak 16)
dan ruang bawah 24.

```
┌────────────────────────────────────────────────────────────────────────────┐
│ Models & runtime                                                           │
│ Engine llama.cpp dijalankan sebagai proses lokal; model GGUF dimuat        │
│ sesuai pilihan di bawah.                                                   │
│                                                                            │
│   ┌──────────────────────────────────────────────────────────────────────┐ │
│   │ [mem] Engine runtime  [READY]                      [Restart]  [Stop] │ │
│   │ Model     C:\Users\khair\.lensetek-agent\lensetek-edge-loop-3b-…     │ │
│   │ Endpoint  http://127.0.0.1:8081/v1                                   │ │
│   │ ▸ Log engine (37 baris)                                              │ │
│   └──────────────────────────────────────────────────────────────────────┘ │
│                                                                            │
│   ┌──────────────────────────────────────────────────────────────────────┐ │
│   │ [box] Model GGUF (1)                      [sync]  [ + Tambah .gguf ] │ │
│   │ (●) lensetek-edge-loop-3b-q4_k_m.gguf                       [folder] │ │
│   │     1.80 GB · C:\Users\khair\.lensetek-agent\lensetek-edge-loop…     │ │
│   └──────────────────────────────────────────────────────────────────────┘ │
│                                                                            │
│   ┌──────────────────────────────────────────────────────────────────────┐ │
│   │ [tune] Parameter inference                                           │ │
│   │ [Port server: 8081]  [Context size: 8192 ▾]  [Max token: 512]        │ │
│   │ Threads   ●────────────────────────────────────  8 / 8               │ │
│   │ Temp      ────●──────────────────────────────────  0.40              │ │
│   │                                  [Simpan]  [Simpan & restart engine] │ │
│   │ Catatan: ctx 8192 + 3B Q4_K_M ≈ 2.5 GB RAM; turunkan ke 4096…        │ │
│   └──────────────────────────────────────────────────────────────────────┘ │
│                                                                            │
│   ┌──────────────────────────────────────────────────────────────────────┐ │
│   │ [bin] Binary llama-server                                 [ Pilih… ] │ │
│   │ C:\Users\khair\.lensetek-agent\bin\llama-server.exe                  │ │
│   │ Deteksi: env LENSETEK_LLAMA_SERVER → folder aplikasi → ./bin → …     │ │
│   └──────────────────────────────────────────────────────────────────────┘ │
└────────────────────────────────────────────────────────────────────────────┘
```

**Kartu Engine runtime** (ikon `memory`)

- Baris judul: ikon `memory`, `Engine runtime` (w700 16 px), pill status **tanpa dot** (label
  sama & warna sama dengan §2.1, font 10,5 px), `Spacer`; lalu spinner 16 px bila status
  `starting`/`stopping`. Saat READY: `OutlinedButton.icon` `refresh` + `Restart`
  (`core.restartEngine()`) dan `FilledButton.tonalIcon` `stop` + `Stop` (`core.stopEngine()`).
  Selain READY: `FilledButton.icon` `play_arrow` + `Start engine` (nonaktif bila sibuk).
- Dua baris kunci–nilai (`_kv`, label 74 px, nilai mono `SelectableText` 12 px):
  - `Model` → path penuh atau `(belum dipilih)`.
  - `Endpoint` → `http://127.0.0.1:<port>/v1` saat READY, selain itu `—`.
- Status ERROR dengan pesan tidak kosong → kotak error merah (sama gayanya dengan kartu error
  chat) berisi `status.message`, mis.: `Model GGUF belum dipilih atau tidak ditemukan. Buka
  tab Models.` / `Binary llama-server tidak ditemukan. …` / `llama-server berhenti (exit N).
  Lihat log engine.` / `Timeout 180 detik menunggu llama-server siap.`
- `ExpansionTile` (dense, tilePadding 0) judul `Log engine (N baris)`: kotak
  `surfaceContainerHighest` tinggi 220 px, padding 10, radius 8; `ListView.builder(reverse:
  true)` sehingga baris **terbaru di atas**, `SelectableText` mono 11,5. Kosong →
  `(belum ada log)`.

**Kartu Model GGUF (N)** (ikon `inventory_2_outlined`)

- Baris judul: ikon, `Model GGUF (<N>)` (w700 16 px), `Spacer`, `IconButton` ikon `sync`
  tooltip `Pindai ulang` → `core.refreshModels()`, `OutlinedButton.icon` `add` + `Tambah .gguf`
  → `openFile` filter ekstensi `.gguf` (dialog OS). Bila file dipilih → `selectModel(path)`
  lalu `refreshModels()`. Tidak ada SnackBar untuk aksi ini.
- Tiap model = `Container` + `ListTile`: radio `radio_button_checked/unchecked`,
  `model.name` (w600), subtitle `<sizeLabel> · <shortPath maks 84>` (12 px, 1 baris ellipsis),
  trailing `IconButton` `folder_open_outlined` tooltip `Buka folder` (buka folder induk file:
  jika folder ada dipakai, jika tidak `dirname(path)`). Baris terpilih: background `primary`
  10%, border `primary` 55%; tidak terpilih: border `outlineVariant` 30%. Klik baris →
  `core.selectModel(path)` (simpan `model_path`; tidak me-restart engine).
- `sizeLabel`: ≥ 1 GiB → `X.XX GB` (mis. `1.80 GB`), di bawahnya `XXX MB`.
- Daftar kosong → teks: `Tidak ada .gguf ditemukan. Tambahkan manual, atau unduh model dari
  Hugging Face.` (fitur unduh belum ada).

**Kartu Parameter inference** (ikon `tune`)

- `Wrap` (spacing 18, runSpacing 16) berisi: `TextField` `Port server` (lebar 150),
  `DropdownButtonFormField` `Context size` (lebar 190; item `2048 token`, `4096 token`,
  `8192 token`, `16384 token`, `32768 token`), `TextField` `Max token output` (lebar 160).
- Slider `Threads` (1 … `Platform.numberOfProcessors`, nilai awal `threads`; kanan `n / max`)
  dan slider `Temp` (0–1,5, 30 divisi, langkah 0,05; kanan `X.XX`).
- Baris tombol rata kanan: `TextButton` `Simpan` → simpan saja; `FilledButton.icon` ikon
  `restart_alt` label `Simpan & restart engine` → simpan lalu `core.restartEngine()`.
  Keduanya nonaktif saat `_saving`; tombol restart menampilkan spinner 15 px.
- `_save`: `port` & `maxTokens` di-parse; bila tidak valid pakai nilai settings lama;
  `ctxSize` dari dropdown, `threads`, `temperature` dari slider. Sukses → SnackBar
  `Pengaturan disimpan.` atau `Pengaturan disimpan, engine direstart.`
- Catatan kecil 11,5 px (teks persis): `Catatan: context 8192 + 3B Q4_K_M ≈ 2.5 GB RAM.
  Turunkan ke 4096 bila RAM < 8 GB.`

**Kartu Binary llama-server** (ikon `settings_applications_outlined`)

- Baris judul + `OutlinedButton.icon` ikon `folder_open` label `Pilih…` → `openFile` (di
  Windows filter `.exe`), simpan `engine_binary` + `saveSettings()`. Path mono
  `SelectableText` 12 px; bila kosong → `(tidak ditemukan — letakkan di ./bin atau
  ~/.lensetek-agent/bin)`.
- Teks bantuan 11,5 px (persis): `Deteksi otomatis: env LENSETEK_LLAMA_SERVER → folder
  aplikasi → ./bin → ~/.lensetek-agent/bin → PATH.`

---

## 4. Tab 2 — `SettingsScreen`

`ListView` terpusat (`maxWidth: 900`, padding 24): judul `Settings`, subjudul
`Preferensi agent & workspace. Semua data tetap di mesin ini.`, lalu 3 kartu dan baris tombol
`Reset percakapan` rata kanan (ruang bawah 24).

```
┌────────────────────────────────────────────────────────────────────────────┐
│ Settings                                                                   │
│ Preferensi agent & workspace. Semua data tetap di mesin ini.               │
│                                                                            │
│   ┌──────────────────────────────────────────────────────────────────────┐ │
│   │ [tune] Agent                                                         │ │
│   │ Bahasa sistem prompt   [ Bahasa Indonesia ▾ ]                        │ │
│   │ Max step    ──●────────────────────────  8 tool-call                 │ │
│   │ Auto-approve aksi destruktif                   [ off ]               │ │
│   │ Jika mati: tulis/hapus/command minta persetujuan (HITL).             │ │
│   └──────────────────────────────────────────────────────────────────────┘ │
│                                                                            │
│   ┌──────────────────────────────────────────────────────────────────────┐ │
│   │ [folder] Workspace                        [ Buka ]  [ Ganti folder ] │ │
│   │ C:\Users\khair\Documents\LensetekWorkspace                           │ │
│   │ Semua tool file & shell dibatasi ke folder ini (di luar ditolak).    │ │
│   └──────────────────────────────────────────────────────────────────────┘ │
│                                                                            │
│   ┌──────────────────────────────────────────────────────────────────────┐ │
│   │ [info] Tentang spike ini                                             │ │
│   │ [x] llama-server sebagai sidecar (spawn, health-check, restart…)     │ │
│   │ [x] Chat streaming (SSE) + markdown + metrik TTFT                    │ │
│   │ [x] Agent loop + parser tool-call ganda                              │ │
│   │ [x] Tool workspace: list/read/write/edit/search/run_command          │ │
│   │ [x] Persetujuan HITL + safety guard perintah berbahaya               │ │
│   │ [ ] RAG SQLite + embedding hash (fase 3)                             │ │
│   │ [ ] MCP, skills, plugin, voice, updater (fase 2–5)                   │ │
│   │ Roadmap lengkap: ANALISIS-KONVERSI-FLUTTER.md                        │ │
│   └──────────────────────────────────────────────────────────────────────┘ │
│                                                                            │
│                                                       [ Reset percakapan ] │
└────────────────────────────────────────────────────────────────────────────┘
```

- **Agent** (ikon `tune`): `DropdownButtonFormField` label `Bahasa sistem prompt`
  (`Bahasa Indonesia` → `id`, `English` → `en`); slider `Max step` 1–12 divisions 11 + teks
  `<n> tool-call`; `SwitchListTile` `Auto-approve aksi destruktif` dengan subtitle persis
  `Jika mati: setiap tulis/hapus/command memunculkan dialog persetujuan (HITL).` Ketiganya
  langsung `core.saveSettings()` (tanpa tombol simpan).
- **Workspace** (ikon `folder_outlined`): `OutlinedButton.icon` `open_in_new` + `Buka`
  (buka folder di file manager OS; bila path belum ada fallback ke `Directory.current`),
  `FilledButton.tonalIcon` `drive_folder_upload` + `Ganti folder` (folder picker native,
  simpan `workspace_path`, SnackBar `Workspace: <path>`). Path mono `SelectableText` 12 px;
  teks bantuan persis: `Semua tool file & shell dipagari ke folder ini. Path di luar
  workspace ditolak.`
- **Tentang spike ini** (ikon `info_outline`): 7 baris `_ScopeRow` (ikon `check_circle` hijau
  `#19C37D` untuk ok, `radio_button_unchecked` abu untuk belum), teks persis:
  1. ✅ `llama-server sebagai sidecar (spawn, health-check, auto-restart, kill tree)`
  2. ✅ `Chat streaming (SSE) + markdown + metrik TTFT`
  3. ✅ `Agent loop 1:1 dari cli-agent/agent.py + parser tool-call ganda`
  4. ✅ `Tool workspace: list/read/write/edit/search/run_command`
  5. ✅ `Persetujuan HITL + safety guard perintah berbahaya`
  6. ⬜ `RAG SQLite + embedding hash (fase 3)`
  7. ⬜ `MCP, skills, plugin, voice, updater (fase 2–5)`
  Footer 12 px: `Roadmap lengkap: ANALISIS-KONVERSI-FLUTTER.md`.
- **Reset percakapan**: `OutlinedButton.icon` `delete_sweep_outlined`; nonaktif saat
  `chat.busy`.
- Tidak ada: pilihan tema (hanya tema gelap), bahasa UI, notifikasi, perangkat audio, info
  versi aplikasi.

---

## 5. Dialog & Overlay

### 5.1 Dialog persetujuan HITL (`showDialog`, `barrierDismissible: false`)

Muncul di atas layar aktif saat tool `write_or_edit_file`, `delete_file`, atau
`run_command` butuh izin (`autoApprove` mati). Pada `run_command`, safety guard dicek
**sebelum** dialog. Judul: ikon `shield_outlined` + `Persetujuan diperlukan`. Konten:
`ConstrainedBox(maxWidth: 620)` → `SingleChildScrollView` → `SelectableText` mono 12,5.
Klik di luar dialog tidak menutupnya; nilai kembali `result ?? false` sehingga jalur tutup
selain `Setuju` menghasilkan `false`.

```
        ┌────────────────────────────────────────────────────────────┐
        │ [shield] Persetujuan diperlukan                            │
        │                                                            │
        │ ┌────────────────────────────────────────────────────────┐ │
        │ │ Menulis file:                                          │ │
        │ │ catatan.md                                             │ │
        │ │                                                        │ │
        │ │ Halo! Perkenalkan dirimu…                              │ │
        │ └────────────────────────────────────────────────────────┘ │
        │                                                            │
        │                                     [ Tolak ]   [ Setuju ] │
        └────────────────────────────────────────────────────────────┘
```

Teks deskripsi yang dikirim tool (pratinjau `content`/`target` dipotong 160 karakter, newline
→ ` ↵ `):

| Tool | Isi dialog |
|---|---|
| `write_or_edit_file` (`mode=write`) | `Menulis file:` · `<path>` · `<preview(content)>` |
| `write_or_edit_file` (`mode=edit`) | `Mengedit file:` · `<path>` · `Ganti:` · `<preview(target)>` · `Dengan:` · `<preview(content)>` |
| `delete_file` | `Menghapus file:` · `<path>` |
| `run_command` | `Menjalankan perintah:` · `<command>` · `Di: <cwd absolut>` |

Tombol: `Tolak` (`TextButton` → `false`) dan `Setuju` (`FilledButton` → `true`). Bila
ditolak, tool mengembalikan `DITOLAK: pengguna tidak menyetujui …` ke model. Bila
`autoApprove` aktif, atau dialog dilewati, tool langsung dieksekusi.

### 5.2 SnackBar (`SnackBarBehavior.floating`, bawah tengah)

| Pemicu | Teks |
|---|---|
| Models `Simpan` | `Pengaturan disimpan.` |
| Models `Simpan & restart engine` | `Pengaturan disimpan, engine direstart.` |
| Settings `Ganti folder` | `Workspace: <path>` |

### 5.3 Tooltip & dialog OS

- Tooltip `IconButton`: `Percakapan baru`, `Restart engine`, `Hentikan engine`,
  `Pindai ulang`, `Buka folder`.
- File picker & folder picker memakai dialog native OS (`file_selector`), bukan widget
  kustom: `.gguf` untuk model, `.exe` untuk binary di Windows, `getDirectoryPath` untuk
  workspace.

---

## 6. State Engine & Keadaan Transien

Pill status di header Chat memakai dot; pill di kartu Engine runtime Models tidak memakai
dot. Label dan warnanya sama:

| State | Pill | Subjudul header Chat | Sisi kanan header Chat |
|---|---|---|---|
| `stopped` | abu `STOPPED` | `Engine belum berjalan` | `[clear]` + `[ Start engine ]` |
| `starting` | kuning `STARTING` | `Menjalankan llama-server…` | spinner 16 px + `[clear]` + `[ Start engine ]` nonaktif |
| `ready` | hijau `READY` | `llama-server :<port> · workspace <shortPath>` | `[clear]` (nonaktif saat chat sibuk) `[restart]` `[stop]` |
| `stopping` | kuning `STOPPING` | `Menghentikan engine…` | spinner 16 px + `[clear]` + `[ Start engine ]` nonaktif |
| `error` | merah `ERROR` | `status.message` | `[clear]` + `[ Start engine ]` |

Keadaan lain yang perlu dikenali:

| Keadaan | Tampilan |
|---|---|
| Belum ada model dipilih | header `Belum ada model dipilih`; `Kirim` nonaktif; footnote composer `Pilih model GGUF di tab Models untuk mulai`; empty state `Belum ada model — buka tab Models`; menekan Start engine → status ERROR `Model GGUF belum dipilih atau tidak ditemukan. Buka tab Models.` |
| Agent sibuk (streaming) | `[clear]` header nonaktif (tidak ada spinner header); hint composer `Agent sedang bekerja…`; tombol merah `Stop`; footnote `Streaming…` + `membatalkan…`; bubble asisten kosong → spinner 14 px + `berpikir…` |
| Metrik TTFT | chip `TTFT <N> ms` muncul begitu `lastFirstToken` terisi (event pertama, termasuk error/fragmen `tool_calls`); `total <X.X> s` baru menyusul setelah giliran selesai (`finally`), mis. `TTFT 930 ms  total 4.2 s`; direset saat kirim berikutnya atau `clear()` |
| Tool sedang berjalan | kartu tool: spinner 13 px di baris judul, argumen bisa belum terisi, belum ada kotak hasil |
| Tool selesai | ikon `check_circle_outline` hijau + kotak hasil mono (maks. 240 px) |
| Tool ditolak / error | kartu error merah, mis. `DITOLAK: perintah terdeteksi berbahaya dan diblokir oleh safety guard.`, `DITOLAK: pengguna tidak menyetujui operasi tulis.`, `ERROR: Exception: Akses di luar workspace ditolak: <path>`, `ERROR: target teks tidak ditemukan di <path>` |
| Batas langkah / circuit breaker | kartu error merah: `Batas langkah (N) tercapai tanpa jawaban final.` / `Circuit breaker: tool call identik berulang. Loop dihentikan.` |
| Engine error | kotak merah di kartu Engine runtime berisi `status.message` + subjudul header merah |
| Daftar model kosong | `Tidak ada .gguf ditemukan. Tambahkan manual, atau unduh model dari Hugging Face.` |
| Log kosong | `(belum ada log)` di dalam ExpansionTile |
| Binary kosong | `(tidak ditemukan — letakkan di ./bin atau ~/.lensetek-agent/bin)` |
| Menyimpan parameter | tombol `Simpan` & `Simpan & restart engine` nonaktif; ikon tombol restart jadi spinner 15 px |
| Workspace dipindah | SnackBar `Workspace: <path>`; path baru di Settings dan subjudul header; dipakai tool mulai giliran berikutnya |

Contoh header saat agent streaming (tanpa `total`):

```
┌────────────────────────────────────────────────────────────────────────────┐
│ [● READY]  lensetek-edge-loop-3b-q4_k_m.gguf      [clear] [restart] [stop] │
│            llama-server :8081 · workspace C:\Users\khair\Documents\Len…    │
│            [TTFT 930 ms]                                                   │
└────────────────────────────────────────────────────────────────────────────┘
```

---

## 7. Alur Runtime (Engine & Agent)

### 7.1 Start / stop engine

```
[Start engine] / [Restart] / streamChat() pertama
        │
        ▼
core.startEngine() / restartEngine() → engine.ensureStarted()
        ├─ status READY & proses ada → selesai
        └─ _starting masih berjalan → tunggu future yang sama (idempoten)
        ▼
_start(): _stopInternal(updateStatus: false) dulu (bersihkan proses lama)
        ├─ modelPath kosong / file tidak ada → status ERROR 'Model GGUF belum dipilih…' + throw
        ├─ binary = engineBinary (jika diisi) atau EngineLocator.findBinary()
        │    tidak ada → status ERROR 'Binary llama-server tidak ditemukan. …' + throw
        ├─ _findFreePort(port): coba port .. port+9, lalu port ephemeral (bind loopback)
        ├─ status STARTING, message 'Menjalankan llama-server…', port & modelName
        ├─ Process.start(binary,
        │     [--model <gguf> --host 127.0.0.1 --port <p> --ctx-size <ctx>
        │      --threads <n> --flash-attn auto --alias lensetek-local],
        │     workingDirectory: dirname(binary))
        ├─ stdout & stderr → saat/baris → core.logs (maks 400; tail engine 200)
        ├─ listener exitCode: bila proses masih aktif & status != STOPPING
        │     → status ERROR 'llama-server berhenti (exit N). Lihat log engine.'
        └─ loop: GET /health (timeout 1 dtk) → jeda 350 ms, sampai 180 dtk
              ├─ HTTP 200 → status READY, message 'Siap', log '[engine] siap di http://127.0.0.1:<p>'
              ├─ sudah exit → status ERROR 'llama-server berhenti saat start. Periksa log engine.' + throw
              └─ > 180 dtk → _stopInternal → status ERROR 'Timeout 180 detik menunggu llama-server siap.' + throw

stop() / engine.dispose():
  ada proses → status STOPPING 'Menghentikan engine…'
  Windows: taskkill /PID <pid> /T /F   ·   OS lain: SIGTERM, tunggu 5 dtk, SIGKILL
  updateStatus → status STOPPED (message kosong)
```

Discovery: `EngineLocator.findBinary()` → env `LENSETEK_LLAMA_SERVER`, folder aplikasi
(`<exe>/llama-server.exe`, `<exe>/bin/…`), `./bin` (direktori kerja), `~/.lensetek-agent/bin`, `PATH`.
`EngineLocator.findModels()` → env `LENSETEK_MODELS_DIR` (prioritas teratas), folder model
terpilih, `./models`, folder kerja, `<folder exe>/models`, `~/.lensetek-agent` (`.gguf` ≥ 1 MB, satu level).

### 7.2 Satu giliran pengguna

```
Pengguna kirim teks (Enter / tombol Kirim; nonaktif bila model kosong atau sibuk)
        │
        ▼
ChatController.send(text): guard kosong / _busy / modelPath kosong
  reset _cancelled, _lastError, _lastFirstToken, _lastTurn; turnStartIndex = entries.length
  entries += user; _busy = true
  buat WorkspaceTools(workspaceRoot, autoApprove, confirm: approvalHandler)
  buat AgentLoop(engine, tools, AgentConfig(maxSteps, maxTokens, temperature, language))
  Stopwatch.start(); await for (event in agent.run(text, history: _history))
        ▼
AgentLoop.run: messages = [system, ...history, user]; callCounts = {}
  untuk step = 0 .. maxSteps-1:
    streamChat(messages, temperature, maxTokens, stop: [<|im_end|>, <|endoftext|>],
               tools: openAiTools)
      POST /v1/chat/completions {model: 'lensetek-local', messages, stream: true,
           temperature, max_tokens, cache_prompt: true, stop, tools}
      SSE delta.content ──────────► yield assistant(teks)
      SSE delta.tool_calls[index] ─► rakit id / name / arguments per index;
           id awal call_<step>_<index>, pakai delta.id sebelum tool_start diumumkan;
           nama pertama muncul → yield tool_start(tool, callId)
    calls = _collectCalls(builders, step, text)
      (builder ber-name; bila kosong → fallback ToolCallParser.parse(text))
    ├─ calls kosong → return (jawaban final selesai)
    └─ ada calls → messages += {role: assistant, content: text|null, tool_calls: calls}
         untuk tiap call (urut index):
           signature 'nama:args.toString()'; count > 2 → yield error 'Circuit breaker: …' → return
           yield tool_call(tool, args, callId) → result = await tools.execute(name, args)
           → yield tool_result(tool, result, callId)
           messages += {role: tool, tool_call_id: call.id, content: result}
  (loop habis tanpa jawaban final) → yield error 'Batas langkah (N) tercapai tanpa jawaban final.'
        ▼
WorkspaceTools.execute(name, args): try { switch(name) } catch (e) { return 'ERROR: $e' }
  • _resolve(path): relatif → join(root); absolut → normalize; cek prefix root (case-insensitive)
       di luar root → throw Exception('Akses di luar workspace ditolak: <raw>')
       lalu resolve symlink/junction (termasuk link menggantung) + root; di luar root asli → throw
  • run_command: kosong → 'ERROR: perintah kosong.'; regex _blockedPatterns cocok →
       'DITOLAK: perintah terdeteksi berbahaya dan diblokir oleh safety guard.'
  • _ask(deskripsi): autoApprove → true; confirm == null → false; else dialog HITL (§5.1)
       tolak → 'DITOLAK: pengguna tidak menyetujui …'
  • eksekusi tool; output di-_clip maks 8000 karakter; run_command via Process.start
       (runInShell, workingDirectory: cwd); timeout 90 dtk → kill process tree
       (Windows taskkill /PID /T /F; OS lain SIGTERM→SIGKILL); decode UTF-8 lossy
       timeout → 'ERROR: perintah timeout setelah 90 detik.'
        ▼
ChatController memetakan AgentEvent (callId stabil per tool call):
  assistant   → buat/append ChatEntry.assistant (streaming) saat delta pertama
  tool_start  → strip blok tool call dari bubble; entri tool baru (args {}), toolsByCallId[callId]
  tool_call   → isi args pada entri toolsByCallId[callId]; fallback cari entri tool tertunda
  tool_result → result pada entri callId (fallback entri tool tertunda cocok nama), hapus dari peta
  error       → ChatEntry.error (kartu merah); _lastError = pesan; resolve semua tool tertunda
  (tiap event: _lastFirstToken ??= stopwatch.elapsed bila belum ada; notifyListeners)
finally: stopwatch.stop(); _lastTurn = elapsed; _busy = false
  resolvePendingTools(_cancelled ? 'Dibatalkan.' : 'ERROR: tidak ada hasil tool.')
  bila !_cancelled: finalText = _lastAssistantTextFrom(turnStartIndex) (hanya giliran ini);
  bila finalText non-kosong: _history += {user, assistant(≤ 4000 char)};
  buang pasangan tertua sampai _history.length <= 12; notifyListeners
```

Catatan pemetaan: `ChatController` mencocokkan `tool_call`/`tool_result` lewat `callId`
(`toolsByCallId`, fallback entri tool tertunda berdasarkan nama), sehingga beberapa `tool_call`
dalam satu langkah tetap terpasang ke kartu masing-masing tanpa spinner tertinggal atau
duplikat. Riwayat hanya memakai teks asisten yang dibuat pada giliran berjalan.

---

## 8. Status & Keadaan Penting (cross-screen)

| Keadaan | Indikator UI | Layar |
|---|---|---|
| Engine belum jalan | pill abu `STOPPED`; subjudul `Engine belum berjalan`; `[clear]` + `Start engine` | Chat header · Models |
| Engine starting/stopping | pill kuning + spinner 16 px; `Start engine` nonaktif; Models: `Restart`/`Stop` belum tampil | Chat header · Models |
| Engine ready | pill hijau `READY`; `llama-server :<port> · workspace <shortPath>`; Models Endpoint `http://127.0.0.1:<port>/v1` + `Restart`/`Stop` | Chat header · Models |
| Engine error | pill merah `ERROR`; subjudul = pesan; kotak error merah di Models | Chat header · Models |
| Model belum dipilih | header `Belum ada model dipilih`; `Kirim` nonaktif; footnote `Pilih model GGUF di tab Models untuk mulai`; empty state `Belum ada model — buka tab Models` | Chat · Models |
| Model dipilih, engine belum start | nama model tampil di header; tombol `Start engine`; memilih/menambah model tidak auto-start | Chat header · Models |
| Agent sibuk (streaming) | `[clear]` nonaktif; hint `Agent sedang bekerja…`; tombol merah `Stop`; footnote `Streaming…` + `membatalkan…`; bubble `berpikir…` bila konten kosong; chip TTFT saja | Chat |
| Giliran selesai | chip `TTFT <N> ms  total <X.X> s`; riwayat diperbarui (≤ 12 pesan) | Chat header |
| Tool berjalan | kartu tool dengan spinner 13 px di baris judul; belum ada kotak hasil | Chat |
| Tool selesai | ikon `check_circle_outline` + kotak hasil mono (maks. 240 px) | Chat |
| Tool ditolak / error / circuit breaker / batas langkah | kartu error merah + pesan | Chat |
| Menunggu persetujuan | dialog modal `Persetujuan diperlukan` (`Tolak` / `Setuju`) | Overlay |
| Auto-approve aktif | switch ON; dialog HITL dilewati untuk tulis/edit/hapus/command (safety guard tetap berlaku) | Settings |
| Workspace dipindah | SnackBar `Workspace: <path>`; path baru di Settings dan subjudul header Chat | Settings · Chat |
| Parameter disimpan | SnackBar `Pengaturan disimpan.` / `Pengaturan disimpan, engine direstart.` | Models |
| Tidak ada .gguf ditemukan | teks kosong di kartu Model GGUF | Models |
| Binary tidak ditemukan | `(tidak ditemukan — letakkan di ./bin atau ~/.lensetek-agent/bin)` | Models |
| Log engine | `ExpansionTile` `Log engine (N baris)`, baris terbaru di atas (maks. 400) | Models |

**Tidak memiliki layar/keadaan di desktop (belum diimplementasi, lihat PRD §3.6):**
pairing/host mobile, voice/STT/TTS/VAD, vision/OCR, RAG/Vault, unduhan model,
MCP/plugin/skills, Scribe/Study/Blackout, Language Coach/Translator, onboarding,
system tray, notifikasi lokal.
