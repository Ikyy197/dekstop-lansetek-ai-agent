# PRD — Lensetek Edge AI Studio (Desktop)

| | |
|---|---|
| **Produk** | Lensetek Edge AI Studio — Desktop (`lensetek_desktop`) |
| **Repo** | `Ikyy197/dekstop-lansetek-ai-agent` |
| **Platform** | Windows x64 (terverifikasi) · macOS & Linux: scaffold tersedia, belum diuji |
| **Stack** | Flutter 3.41 / Dart 3.11 · Material 3 tema gelap · `llama-server` (llama.cpp) sidecar |
| **Versi aplikasi** | 0.1.0+1 (`pubspec.yaml`) |
| **Versi dokumen** | 2.1 — diperbarui 17 Des 2026 (perbaikan stabilitas & konsistensi dari audit) |
| **Status** | Spike Opsi A selesai & terverifikasi di Windows; build release tersedia |

> Dokumen ini menggantikan versi mobile (`mobile-lensetek-ai-agent`). Seluruh
> isi diverifikasi langsung dari `lib/`, `tool/`, `test/`, dan
> `windows/runner/`. Fitur yang belum ada ditandai **Belum diimplementasi**.

---

## 1. Visi Produk

Aplikasi **desktop native** yang menjalankan asisten/agent AI otonom
**sepenuhnya di mesin pengguna**: membaca dan menulis file di satu folder
workspace, menjalankan perintah shell dengan izin pengguna, dan menjawab
pertanyaan — semuanya di atas model GGUF 3B yang dilayani `llama-server`
(llama.cpp) sebagai proses lokal.

Tidak ada cloud, tidak ada biaya API, dan tidak ada runtime Python yang perlu
dipasang pengguna. Data (percakapan, isi file, perintah) tidak pernah keluar
dari komputer.

> **Prinsip inti**: *Satu aplikasi native, otak tetap engine lokal yang sudah
> terbukti, aksi file/shell selalu di bawah kendali pengguna.*

**Diferensiasi vs harness lama / chatbot cloud:**

- **Native window, bukan browser** — tidak perlu membuka `localhost:3000`,
  tidak ada venv Python, tidak ada dua bahasa (Python + HTML/JS) di runtime.
- **Agent yang benar-benar bekerja** — 6 tool workspace (baca, cari, tulis,
  edit, hapus, `run_command`) dengan sandbox path dan persetujuan HITL.
- **Cepat di kelas SLM** — token pertama 0,85–1,04 dtk pada mesin referensi
  (gate < 3 dtk) untuk model 3B Q4_K_M.
- **Ringan** — build release Windows 29,4 MB (tanpa bobot model; GGUF 1,80 GB
  terpisah di disk).
- **Bisa diuji tanpa GUI** — lapisan engine + agent bebas Flutter dan diuji
  lewat `dart run tool/probe.dart`, di samping 20 unit test (5 berkas).

**Catatan posisi produk:** desktop ini **belum** berperan sebagai host/server
pairing untuk mobile (tidak ada Studio API, PIN/QR, WebSocket, atau daftar
perangkat). Lihat §3.6.

---

## 2. Target Pengguna & Persona

| Persona | Kebutuhan utama | Fitur kunci di desktop |
|---|---|---|
| **Pengguna workstation pribadi** | Asisten yang bisa mengubah file lokal tanpa data keluar | Chat + tool workspace + HITL |
| **Developer / operator teknis** | Agent cepat untuk baca/ringkas/tulis file dan perintah shell di folder kerja | `read_file`, `write_or_edit_file`, `run_command`, log engine |
| **Pengguna offline / lapangan** | Tetap produktif tanpa internet | Engine + model + tool 100% lokal setelah dipasang manual |
| **Penguji / peneliti SLM** | Mengukur TTFT, boot, dan keandalan tool calling model 3B | Metrik TTFT/total di header · `tool/probe.dart` · log engine |

---

## 3. Ruang Lingkup Fitur

### 3.1 Chat & Agent Loop (tab *Chat*) — inti produk · ✅

- **Satu percakapan aktif** (tanpa daftar sesi/riwayat persisten). Riwayat
  yang dikirim ke model (`_history`) disimpan di memori: maksimal **12 pesan**
  (6 pasang), hanya ditambah bila giliran tidak dibatalkan dan ada teks
  asisten dari **giliran berjalan**; jawaban asisten dipotong **4000 karakter**
  sebelum disimpan. Giliran tanpa teks asisten tidak menambah pasangan riwayat
  dan tidak meminjam teks dari giliran sebelumnya (`_lastAssistantTextFrom`).
- **Streaming SSE** dari `POST http://127.0.0.1:<port>/v1/chat/completions`.
  Teks asisten dirender sebagai markdown (blok kode, blockquote, selectable).
- **Metrik di header** (`_MetricChip`, ikon `speed`): `TTFT <N> ms` muncul
  setelah event pertama apa pun (`_lastFirstToken ??= elapsed` di loop event —
  teks, fragmen `tool_calls`, atau error) dan diukur dari **potongan pertama
  apa pun**. Nilai `total <X.X> s` (durasi giliran, desimal titik, mis.
  `total 4.2 s`) baru ditambahkan setelah giliran selesai (`finally`). Chip
  direset saat kirim berikutnya atau `clear()`.
- **Tombol Stop** saat agent sibuk (`cancelActive()` menutup koneksi HTTP
  aktif; pembatalan tidak ditampilkan sebagai error). **Percakapan baru**
  menghapus percakapan + riwayat (nonaktif saat sibuk).
- **Agent loop multi-langkah** (`AgentLoop`, port dari `cli-agent/agent.py`):
  - System prompt ID/EN dengan 6 aturan kerja (termasuk aturan #6: `content`
    file hanya berisi teks yang diminta, bukan system prompt).
  - **Native tool calling wajib**: array `tools` skema OpenAI dikirim ke
    `llama-server` (tanpa `--jinja` eksplisit — default llama-server);
    hasilnya `delta.tool_calls` bertahap yang dirakit per `index`.
  - Hasil tool dikirim balik sebagai pesan `role: "tool"` + `tool_call_id`.
  - **Fallback parser teks** (`ToolCallParser`): tag `<tool_call>…</tool_call>`
    atau objek JSON mentah `{name, arguments|parameters}` bila model tidak
    mengeluarkan `tool_calls`.
  - **Batas langkah** `maxSteps` (default 8, slider 1–12 di Settings). Bila
    loop habis tanpa jawaban final → event error `Batas langkah (N) tercapai
    tanpa jawaban final.` (kartu error merah).
  - **Circuit breaker**: signature `nama:args` identik yang dipanggil
    > 2 kali dalam satu giliran menghentikan loop dengan pesan error.
  - Stop token: `<|im_end|>`, `<|endoftext|>`.
  - Event `tool_start` diumumkan segera saat nama tool terdeteksi (membawa
    `callId`), sehingga kartu tool muncul tanpa menunggu argumen selesai.
  - Beberapa `tool_call` dalam satu langkah didukung: tiap call punya `callId`
    stabil (`call_<step>_<index>` atau `id` dari server) yang sama pada event
    `tool_start`, `tool_call`, dan `tool_result`.
- **Kartu tool** di chat: nama tool, argumen `key: nilai` (newline → ` ↵ `,
  nilai dipotong 120 karakter + `…`, total argumen di-clip 400 karakter),
  spinner 13 px saat menunggu hasil, ikon `check_circle_outline` saat selesai,
  hasil dalam kotak mono tinggi maks. 240 px (di-clip 6000 karakter + penanda
  sisa). **Kartu error** merah untuk kegagalan/penolakan/circuit breaker/batas
  langkah. Pemetaan UI memakai `callId` (`toolsByCallId`) dengan fallback ke
  entri tool tertunda; bila beberapa `tool_call` muncul dalam satu langkah,
  masing-masing terpasang ke kartu sendiri tanpa spinner menggantung atau
  duplikasi. Semua kartu tool yang masih tertunda diisi pesan error saat
  terjadi error, pembatalan, atau di akhir `finally`.
  Belum ada tombol lampiran, mikrofon, pemilih model di composer, atau daftar
  sesi.
- **Bahasa system prompt** bisa diganti `Bahasa Indonesia` / `English` di
  Settings. Antarmuka sendiri hanya berbahasa Indonesia (belum ada i18n).

### 3.2 Workspace Tools, Sandbox & HITL · ✅

| Tool | Argumen | Perilaku / batas |
|---|---|---|
| `list_dir` | `path="."` | Daftar terurut: `[DIR ] nama/`, `[FILE] nama (ukuran)`; kosong → `(folder kosong)` |
| `search_files` | `query`, `root_path="."` | Pencarian nama berbasis stack (DFS); maks. 60 hit / 2000 entri; lewati `.git`, `node_modules`, `build` |
| `read_file` | `path`, `start_line=1`, `end_line=160` | Nomor baris 1-based; maks. 400 baris per panggilan; beri petunjuk sisa baris |
| `write_or_edit_file` | `path`, `mode=write\|edit`, `content`, `target` | `write` membuat folder induk; `edit` = `replaceFirst(target→content)`, error bila `target` tidak ada |
| `delete_file` | `path` | Hapus file (butuh persetujuan) |
| `run_command` | `command`, `cwd="."` | `Process.start(runInShell, workingDirectory)`; timeout **90 dtk** (default, dapat dikonfigurasi di konstruktor); saat timeout seluruh process tree dibunuh (`taskkill /PID <pid> /T /F` di Windows; SIGTERM→SIGKILL di OS lain) dan mengembalikan `ERROR: perintah timeout setelah 90 detik.`; keluaran `exit_code: N` + blok `--- stdout ---`/`--- stderr ---` (UTF-8 lossy), di-clip 8000 karakter; error/timeout dikembalikan sebagai teks |

- **Sandbox workspace**: setiap path dinormalisasi secara string; path relatif
  di-join ke root workspace; path absolut hanya boleh bila berada **di dalam**
  root (cek prefix case-insensitive). Setelah itu path target dan root
  di-resolve symlink/junction-nya (termasuk link menggantung) dan dicek ulang
  terhadap root asli, sehingga link di dalam workspace yang menunjuk ke luar
  tetap ditolak, sedangkan link yang menunjuk ke dalam workspace diizinkan.
  Akses di luar workspace melempar
  `Exception('Akses di luar workspace ditolak: <path>')` yang ditangkap
  `execute()` menjadi `ERROR: Exception: Akses di luar workspace ditolak: <path>`.
- **Human-in-the-Loop (HITL)**: `write_or_edit_file` (write/edit), `delete_file`,
  dan `run_command` memanggil `confirm(description)` → dialog **"Persetujuan
  diperlukan"** berisi pratinjau aksi (path/isi/perintah; pratinjau isi/target
  dipotong 160 karakter, newline → ` ↵ `). **Auto-approve** default **mati**;
  bisa diaktifkan di Settings. Bila `confirm == null` (handler tidak terpasang,
  mis. layar Chat sudah dispose), aksi destruktif **ditolak** (fail-safe).
  `autoApprove` melewati dialog tetapi **tidak** melewati safety guard.
- **Safety guard** (regex, hanya `run_command`, dicek **sebelum** dialog HITL):
  `format`/`format.com`, `diskpart`, `bcdedit`, `shutdown`, `del /s|/f|/q`,
  `rd /s`, `rm -rf /`, `mkfs`, dan redirect ke drive letter
  (`> C:\…` atau `> \\.\C:\…`). Perintah yang cocok ditolak dengan pesan
  `DITOLAK: perintah terdeteksi berbahaya dan diblokir oleh safety guard.`
- **Batasan yang diketahui**: regex bukan sandbox OS — perintah yang disetujui
  berjalan dengan hak pengguna; belum ada audit log persisten;
  `delete_file` hanya untuk file (bukan folder); belum ada blokir jaringan;
  symlink/junction yang mengarah ke luar ditolak, tetapi belum ada sandbox
  level OS/container.

### 3.3 Engine Runtime & Model GGUF (tab *Models*) · ✅

- **`llama-server` sebagai sidecar** — di-spawn via `Process.start` dengan
  `workingDirectory: dirname(binary)` dan argumen (urut):
  `--model <gguf> --host 127.0.0.1 --port <port> --ctx-size <ctx> --threads <n> --flash-attn auto --alias lensetek-local`.
  Binary build 12675 (`1.0.0-dev`, commit c212d25ad) di mesin uji.
- **Lifecycle**: `_start()` selalu membersihkan proses lama dulu
  (`_stopInternal(updateStatus: false)`), lalu memvalidasi model & binary
  sebelum memilih port. `ensureStarted()` idempoten (aman dipanggil paralel via
  `_starting`); `restart()` = stop + start; `stop()` mematikan proses.
  Di Windows: `taskkill /PID <pid> /T /F` (kill tree); OS lain: SIGTERM lalu
  SIGKILL setelah 5 dtk. `AppLifecycleListener.onExitRequested` memanggil
  `core.shutdown()` → `engine.dispose()` sehingga `llama-server` ikut berhenti
  saat jendela ditutup.
- **Status engine** (`EngineState`): `stopped`, `starting`, `ready`,
  `stopping`, `error` (dengan `message`). Pesan error validasi:
  `Model GGUF belum dipilih atau tidak ditemukan. Buka tab Models.` /
  `Binary llama-server tidak ditemukan. Set path-nya di tab Models (atau letakkan di ./bin / ~/.lensetek-agent/bin).`
  / `Gagal menjalankan llama-server: <error>`. Proses keluar tak terduga saat
  status bukan `stopping` → ERROR `llama-server berhenti (exit N). Lihat log
  engine.`; bila sudah keluar saat menunggu health → ERROR `llama-server
  berhenti saat start. Periksa log engine.`; lewat 180 dtk → proses di-stop,
  ERROR `Timeout 180 detik menunggu llama-server siap.` Health-check
  `GET /health` tiap **350 ms** hingga **180 dtk** (timeout per cek 1 dtk);
  HTTP 200 → READY `Siap` + log `[engine] siap di http://127.0.0.1:<port>`.
- **Port**: `_findFreePort` mencoba `port..port+9` (default mulai **8081**),
  lalu port ephemeral bila semuanya terpakai.
- **Log engine**: baris stdout/stderr `llama-server` (plus baris perintah spawn
  dan pesan engine) masuk ke `AppCore.logs` (maks. **400 baris**, urutan lama →
  baru; engine juga menyimpan tail 200 baris yang tidak dipakai UI) dan
  ditampilkan di `ExpansionTile` **Log engine (N baris)** sebagai kotak tinggi
  220 px dengan `ListView(reverse: true)` — baris **terbaru di atas**,
  `SelectableText` mono 11,5; kosong → `(belum ada log)`.
- **Tidak ada auto-start** engine saat aplikasi dibuka — tidak ada pemanggilan
  `ensureStarted()` di `main.dart`; pengguna menekan **Start engine**
  (tombol di header Chat atau kartu Engine runtime Models).
- **Discovery binary** (`EngineLocator.findBinary`, urut):
  1. env `LENSETEK_LLAMA_SERVER`
  2. folder executable aplikasi (`<folder exe>/llama-server[.exe]`, lalu
     `<folder exe>/bin/llama-server[.exe]`)
  3. `./bin/llama-server[.exe]` (relatif direktori kerja)
  4. `~/.lensetek-agent/bin/llama-server[.exe]`
  5. `PATH`
  Bisa dioverride manual lewat tombol **Pilih…** di kartu *Binary llama-server*.
- **Discovery model** (`EngineLocator.findModels`, satu level per folder,
  hanya file `.gguf` ≥ 1 MB): env `LENSETEK_MODELS_DIR` (**prioritas teratas**
  bila diset), folder dari path model terpilih (bila ada), `./models`, folder
  kerja (`./`), `<folder exe>/models`, `~/.lensetek-agent`. Path dinormalisasi,
  dideduplikasi case-insensitive, diurutkan alfabetis berdasarkan nama file.
  **Belum ada** unduhan model dari Hugging Face. Daftar di UI diperbarui saat
  `AppCore.init()`, setelah **Tambah .gguf**, dan lewat tombol **Pindai ulang**
  (`refreshModels()`).
- **Nilai awal saat `SettingsStore.load()`** (prefs kosong): model default
  dipilih otomatis dari hasil scan (utamakan nama yang mengandung `lensetek`
  atau `edge-loop`, jika tidak ada → model pertama; jika daftar kosong →
  `model_path` kosong); binary default = `EngineLocator.findBinary()` (bisa
  kosong). Nilai yang sudah tersimpan di prefs selalu dipakai apa adanya.
- **Pemilihan model**: klik baris model → `selectModel(path)` menyimpan
  `model_path` (tidak me-restart engine yang sedang jalan; model baru berlaku
  setelah Start/Restart). Baris terpilih di-highlight. Tombol **Tambah .gguf**
  membuka file picker `.gguf` lalu menyimpan pilihan + memindai ulang daftar;
  ikon **Buka folder** (`folder_open_outlined`) membuka folder induk file model
  di Explorer/Finder/`xdg-open`. Tidak ada SnackBar untuk aksi ini.
- **Parameter inference** (kartu *Parameter inference*):

| Parameter | Default | Rentang / opsi |
|---|---|---|
| Port server | 8081 | input angka |
| Context size (`--ctx-size`) | **8192** | 2048 / 4096 / 8192 / 16384 / 32768 |
| Max token output | 512 | input angka |
| Threads | **`recommendedThreads()`** konsisten di `EngineConfig`, `AppSettings`, dan `SettingsStore.load` (prefs kosong): `n ≤ 2 → n`; `3–8 → n−1`; `n > 8 → 8` — `n = Platform.numberOfProcessors`; mesin referensi 12 logical → **8**. | slider 1 … `Platform.numberOfProcessors` (mesin referensi 12) |
| Temperature | **0,40** konsisten di `EngineConfig.defaultTemperature`, `AppSettings`, `AgentConfig`, `LlamaServerEngine.streamChat`, dan fallback `SettingsStore.load` | slider 0,00–1,50 (30 divisi; langkah 0,05) |

  Tombol **Simpan** (persist saja) dan **Simpan & restart engine** (simpan →
  `restartEngine()`). Input `Port server`/`Max token output` yang bukan angka
  memakai nilai settings lama. Saat menyimpan, kedua tombol nonaktif dan ikon
  tombol restart menjadi spinner; sukses → SnackBar `Pengaturan disimpan.` /
  `Pengaturan disimpan, engine direstart.` Catatan di UI (teks persis):
  `Catatan: context 8192 + 3B Q4_K_M ≈ 2.5 GB RAM. Turunkan ke 4096 bila RAM < 8 GB.`
  (estimasi, belum diukur formal).
- **Backend komputasi**: aplikasi **tidak mengekspos pemilihan backend GPU**
  (CUDA/Vulkan/ROCm/Metal/DirectML) — ia memakai binary `llama-server` yang
  tersedia apa adanya dengan `--flash-attn auto`. Pengukuran dilakukan dengan
  konfigurasi CPU 8 thread.

### 3.4 Settings & Persistensi (tab *Settings*) · ✅

- **Agent**: dropdown bahasa system prompt (ID/EN), slider `Max step` 1–12
  (`N tool-call`), switch *Auto-approve aksi destruktif* (default nonaktif).
  Ketiganya tersimpan otomatis.
- **Workspace**: tombol **Buka** (buka folder di file manager OS; bila path
  belum ada fallback ke `Directory.current`) dan **Ganti folder** (folder
  picker native; simpan `workspace_path`; SnackBar `Workspace: <path>`).
  Default: Windows `%USERPROFILE%\Documents\LensetekWorkspace`; OS lain
  `$HOME/LensetekWorkspace` (fallback `./workspace`). Folder dibuat saat
  `AppCore.init()` (error diabaikan). Path workspace yang tersimpan dipakai
  `WorkspaceTools` mulai giliran berikutnya (tidak perlu restart engine).
- **Tentang spike ini**: daftar cakupan — 5 item tercentang (engine sidecar,
  chat streaming + markdown + TTFT, agent loop + parser ganda, 6 tool
  workspace, HITL + safety guard) dan 2 item belum (RAG SQLite + embedding;
  MCP/skills/plugin/voice/updater). **Versi aplikasi tidak ditampilkan** di
  layar ini.
- **Reset percakapan** (nonaktif saat sibuk).
- **Persistensi** `shared_preferences` dengan 11 key:
  `model_path`, `engine_binary`, `server_port`, `ctx_size`, `threads`,
  `temperature`, `max_tokens`, `max_steps`, `language`, `auto_approve`,
  `workspace_path`.
- **Belum ada**: pilihan tema (hanya tema gelap), ganti bahasa UI, suara,
  perangkat audio, notifikasi, dan info versi di UI.

### 3.5 Tooling Headless & Pengujian · ✅

- `dart run tool/probe.dart [path/model.gguf] [--math] [--agent]` — smoke test
  tanpa build Flutter: pilih model otomatis (utamakan `lensetek`/`edge-loop`),
  `EngineLocator.findBinary()`, spawn engine, ukur boot + TTFT chunk teks
  (gate < 3000 ms hanya peringatan `PERINGATAN`), lalu hentikan engine.
  `--math` mengganti prompt menjadi `Berapa hasil 1 + 15? Jawab singkat.`;
  `--agent` menjalankan giliran agent (workspace temp, `autoApprove: true`,
  `maxSteps: 4`, `maxTokens: 384`) dengan prompt membuat `hello.md`, lalu
  **memeriksa keberadaan file** dan mencetak isinya (probe tidak meng-assert
  isi file; verifikasi isi `Halo dari Lensetek` dilakukan manual saat uji).
- 20 unit test (5 berkas): perakitan delta `tool_calls`, beberapa `tool_call`
  dalam satu langkah dengan `callId` stabil, jawaban tanpa tool, fallback
  parser, circuit breaker, sandbox path + traversal, safety guard; riwayat
  giliran tanpa teks asisten dan pemetaan dua kartu tool satu langkah
  (`ChatController`); penolakan symlink/junction ke luar workspace, izin
  symlink ke dalam, dan timeout `run_command` yang membunuh proses
  (`WorkspaceTools`); default temperature 0,4 / threads `recommendedThreads()` /
  prioritas `LENSETEK_MODELS_DIR` (`config_defaults_test.dart`); serta 4 test
  parser. `flutter analyze`: 0 issue · `flutter test`: 20/20 lulus.

### 3.6 Fitur yang Belum Diimplementasi (Roadmap) · ⏳

Semua item berikut **tidak ada** di kode saat ini:

| Area | Status | Catatan |
|---|---|---|
| Pairing / host mobile (Studio API, PIN/QR, WebSocket, daftar perangkat) | **Belum diimplementasi** | Desktop bukan server pairing |
| Voice: STT/TTS/VAD, voice companion, pemilihan mikrofon | **Belum diimplementasi** | — |
| Vision / OCR gambar, lampiran file di chat | **Belum diimplementasi** | Composer tidak punya tombol lampiran |
| RAG lokal (SQLite + embedding hash), Vault terenkripsi | **Belum diimplementasi** | Disebut sebagai fase 3 di layar Settings |
| Model Hub: katalog, unduhan resumable, verifikasi hash, preset RAM | **Belum diimplementasi** | Model harus sudah ada di disk |
| MCP client, skills, plugin host | **Belum diimplementasi** | Disebut fase 2–5 |
| Scribe, Study, Language Coach/Translator, Survival/Blackout | **Belum diimplementasi** | Tidak ada padanan di desktop |
| System tray, shortcut global, drag-and-drop, multi-pane/split view | **Belum diimplementasi** | — |
| Audit log persisten, enkripsi at-rest, sandbox level OS | **Belum diimplementasi** | Lihat batasan §3.2 |
| Auto-update, installer/MSIX, code signing, single-instance lock | **Belum diimplementasi** | Distribusi masih folder `Release/` |
| i18n UI, tema terang, onboarding | **Belum diimplementasi** | UI Indonesia, tema gelap |
| Connector enterprise (Modbus/OPC-UA/HL7/DICOM, SQLCipher, RBAC, fleet OTA) | Sengaja tidak diport | — |

---

## 4. Arsitektur Teknis (ringkas)

```
┌─ UI (Flutter, Material 3, tema gelap) ─────────────────────────────────────┐
│ app.dart  MaterialApp → LensetekApp → HomeShell                            │
│   HomeShell: NavigationRail + VerticalDivider + Expanded(IndexedStack)     │
│     features/chat/chat_screen.dart         ChatScreen + ChatController     │
│     features/models/models_screen.dart     ModelsScreen                    │
│     features/settings/settings_screen.dart SettingsScreen                  │
│   ui/theme.dart  tema gelap · monoStyle · shortPath                        │
│   windows/runner/main.cpp  judul window · 1200×760 → FitToWorkArea 92%     │
└────────────────────────────────────────────────────────────────────────────┘
                                   │ AnimatedBuilder(core)
┌─ State & Controller ───────────────────────────────────────────────────────┐
│ ChatController  entries · busy · TTFT/total · riwayat 12 · toolsByCallId   │
│                 · approvalHandler                                          │
│ AppCore         composition root: engine · chat · models · logs(≤400)      │
│ SettingsStore   11 key shared_preferences · AppSettings                    │
└────────────────────────────────────────────────────────────────────────────┘
                                   │ AgentLoop.run(text, history) → Stream<AgentEvent>
┌─ Agent Core (Dart, bebas Flutter) ─────────────────────────────────────────┐
│ AgentLoop       prompt ID/EN (6 aturan) · maxSteps · circuit breaker       │
│                 · AgentEvent.callId stabil untuk multi-tool_call           │
│ ToolCallParser  fallback <tool_call>…</tool_call> / objek JSON mentah      │
│ WorkspaceTools  6 tool (openAiTools) · sandbox path + resolve symlink      │
│                 · safety guard · HITL · output clip 8000 char              │
│                 · run_command timeout 90 dtk + kill process tree           │
└────────────────────────────────────────────────────────────────────────────┘
                                   │ LlmEngine.streamChat() → Stream<ChatChunk>
┌─ Engine Layer (Dart, bebas Flutter) ───────────────────────────────────────┐
│ LlamaServerEngine  spawn · /health 350 ms (1 dtk/cek, 180 dtk) · SSE       │
│                    taskkill /T /F (Windows) · SIGTERM→SIGKILL (OS lain)    │
│ EngineConfig       argumen spawn · default temp 0.4 · recommendedThreads() │
│ EngineLocator      discovery binary & .gguf · env LENSETEK_MODELS_DIR      │
└────────────────────────────────────────────────────────────────────────────┘
                                   │ HTTP 127.0.0.1:<port> OpenAI-compatible + SSE
                                   ▼
                   llama-server.exe (proses anak, llama.cpp build 12675)
                     └─ GGUF lokal (mis. lensetek-edge-loop-3b-q4_k_m.gguf · 1,80 GB)
```

**Model & perangkat keras (terverifikasi di mesin referensi):**

| Komponen | Nilai |
|---|---|
| Model referensi | `lensetek-edge-loop-3b-q4_k_m.gguf` — GGUF Q4_K_M, 1,80 GB (1.929.902.688 byte) |
| Model lain | Semua `.gguf` ≥ 1 MB di folder pencarian bisa dipilih; belum diuji |
| Context default | 8192 token (opsi 2048 / 4096 / 8192 / 16384 / 32768) |
| Threads | 8 dipakai saat pengukuran; default `recommendedThreads()` = 8 di mesin referensi (12 logical processor) |
| Port | 8081 (fallback 8082–8090, lalu ephemeral) |
| Backend | Binary `llama-server` build 12675 (`1.0.0-dev`, commit c212d25ad) di mesin uji; argumen `--flash-attn auto`; tanpa pemilih GPU di aplikasi |
| Mesin referensi | Windows 11 Home Single Language · Intel Core i5-1235U (10 core / 12 logical) · RAM 8 GB (7,7 GB terlihat OS) |
| RAM | Estimasi UI ±2,5 GB untuk ctx 8192 + 3B Q4_K_M (belum diukur formal); RAM terpasang 8 GB |
| Ukuran aplikasi | 29,4 MB (folder release Windows) |
| Model suara/vision/embedding | Tidak ada |

---

## 5. Persyaratan Non-Fungsional

| Aspek | Ketentuan |
|---|---|
| Privasi data | 100% lokal; koneksi HTTP hanya ke `127.0.0.1`; tanpa telemetri/cloud. Catatan: `run_command` yang disetujui pengguna dapat mengakses jaringan atas kehendak perintah/model |
| Offline | Semua fitur inti (chat, tool, engine) bekerja tanpa internet; model & binary harus sudah tersedia di disk |
| Kinerja | Gate TTFT < 3 dtk tercapai di mesin referensi (849–1.044 ms); boot 7,5–9,9 dtk; target laptop low-end **[TBD - perlu benchmark desktop]** |
| Ketahanan | Health poll `GET /health` timeout 1 dtk tiap 350 ms hingga 180 dtk; **tidak ada timeout per-permintaan SSE** (durasi dibatasi `max_tokens`; pengguna bisa Stop); `run_command` timeout 90 dtk membunuh seluruh process tree (`taskkill /PID <pid> /T /F` di Windows; SIGTERM→SIGKILL di OS lain); engine exit tak terduga → status ERROR; kill tree engine di Windows (`taskkill /T /F`) |
| Keamanan | HITL default aktif; auto-approve opsional (tidak melewati safety guard); sandbox path workspace menormalisasi string lalu me-resolve symlink/junction terhadap root asli (link ke luar/dangling ditolak); safety guard regex hanya di `run_command`; belum ada enkripsi at-rest, audit log persisten, atau sandbox level OS |
| Bahasa | UI Indonesia; system prompt ID/EN; belum ada framework i18n |
| Kompatibilitas | Windows x64 terverifikasi (Flutter 3.41, VS Build Tools C++ + Developer Mode untuk build); macOS/Linux scaffold ada, belum diuji |
| Pengalaman pengguna | Tema gelap Material 3; teks hasil bisa diseleksi; kirim dengan Enter; umpan balik status engine/error/kartu tool real-time |
| Packaging | Folder `build\windows\x64\runner\Release\` (exe + DLL + `data/`); belum ada installer |

---

## 6. Metrik Keberhasilan

**Sudah terukur di mesin referensi (Windows 11, i5-1235U 8 thread, RAM 8 GB, 3B Q4_K_M, ctx 8192):**

- ✅ Boot engine sampai READY: **7,5–9,9 dtk** (target < 10 dtk; README mencatat 7,5–8,2 dtk, rentang penuh di ANALISIS §1a).
- ✅ TTFT potongan pertama: **849–1.044 ms** (gate < 3 dtk).
- ✅ Throughput: **~12 tok/s**.
- ✅ Native tool calling (`finish_reason: tool_calls`) pada model 3B.
- ✅ Agent membuat `hello.md` dengan isi tepat `Halo dari Lensetek` (hasil uji probe + aplikasi dicatat manual; probe hanya meng-assert keberadaan file).
- ✅ Build release Windows: **29,4 MB**, jendela terbuka dengan judul yang benar.
- ✅ `flutter analyze`: 0 issue · `flutter test`: **20/20 lulus** (7 `agent_loop_test`, 4 `tool_call_parser_test`, 3 `chat_controller_test`, 4 `workspace_tools_test`, 2 `config_defaults_test`); `dart run tool/probe.dart --agent`: OK (isi `hello.md` tepat `Halo dari Lensetek`).

**Belum terverifikasi / target berikutnya:**

- ⏳ Kestabilan multi-turn & sesi panjang (memory, kebocoran proses) — **[TBD - perlu benchmark desktop]**.
- ⏳ Performa di laptop 4 core / RAM 8 GB — **[TBD - perlu benchmark desktop]**.
- ⏳ Build & run di macOS dan Linux — **[TBD - belum diuji]**.
- ⏳ Akurasi isi file (model 3B sesekali masih menyalin potongan system prompt) — **[TBD - uji lebih banyak skenario]**.
- ⏳ Crash rate < 1% per sesi — **[TBD - butuh uji panjang; aplikasi tidak punya telemetri]**.

---

## 7. Engineering Notes (pelajaran nyata dari desktop)

1. **Native tool calling wajib untuk model 3B.** Instruksi format tool di
   system prompt diabaikan model; array `tools` skema OpenAI harus dikirim
   agar llama-server menghasilkan `delta.tool_calls`. Parser teks
   (`<tool_call>` / JSON mentah) hanya fallback.
2. **Hasil tool harus dikirim sebagai `role: "tool"` + `tool_call_id`**,
   bukan diselipkan ke `role: "user"`.
3. **TTFT harus diukur dari potongan pertama apa pun** (termasuk fragmen
   `tool_calls`). Model sering memanggil tool tanpa teks; mengukur dari teks
   pertama membuat TTFT tampak ~50 dtk. Untuk UX, event `tool_start`
   diumumkan begitu nama tool terdeteksi agar kartu tool langsung muncul.
4. **Giliran tool bisa lambat** (hingga puluhan detik) bila model tidak
   mengeluarkan stop token dan berhenti di `max_tokens` — dibatasi lewat
   `max_tokens` dan tombol Stop; tidak ada timeout per-permintaan di klien SSE.
5. **Model 3B bisa menyalin potongan system prompt ke `content` file.**
   Mitigasi: aturan #6 di system prompt ("`content` hanya teks yang diminta")
   dan suhu rendah. Masih mungkin terjadi sesekali — uji isi file hasil.
6. **Ukuran jendela harus dipaskan setelah window dibuat.** Jendela dibuat
   `1200×760` di origin `(40,40)`; `Win32Window::Create` mengalikan ukuran
   dengan skala DPI (150%/RDP bisa membuat jendela lebih besar dari layar).
   `FitToWorkArea()` di `windows/runner/main.cpp` lalu memakai `SetWindowPos`
   dalam piksel fisik: 92% area kerja monitor, terpusat.
7. **Kill tree di Windows.** `process.kill()` tidak cukup untuk proses anak;
   gunakan `taskkill /PID <pid> /T /F`; OS lain SIGTERM + timeout 5 dtk
   sebelum SIGKILL.
8. **Build Windows butuh toolchain C++ + Developer Mode.** Workload
   "Desktop development with C++" (VS 2022 Build Tools) dan symlink support
   untuk `flutter pub get`. Tanpa itu, `dart run tool/probe.dart` dan
   `flutter test` tetap bisa dijalankan.
9. **`flutter_markdown` sudah discontinued di pub.dev** — untuk produksi
   migrasikan ke `flutter_markdown_plus` (API kompatibel).
10. **Default temperature & threads disatukan (✅ diperbaiki 17 Des 2026).**
    `EngineConfig.defaultTemperature = 0.4` menjadi satu-satunya default
    (dipakai `AppSettings`, `AgentConfig`, `streamChat`, dan fallback
    `SettingsStore.load`). Threads default selalu `recommendedThreads()` di
    seluruh konstruktor dan `SettingsStore.load()`.
11. **`LENSETEK_MODELS_DIR` diimplementasikan (✅ diperbaiki).**
    `EngineLocator.modelDirs()`/`findModels()` membaca env tersebut sebagai
    folder prioritas paling atas; fallback `<folder exe>/models` tetap dicari
    untuk aplikasi yang dibuka dari shortcut.
12. **`toolSpecs` dihapus (✅ diperbaiki).** `WorkspaceTools` hanya
    menyediakan `openAiTools` yang dikirim ke model.
13. **Bug pemilihan teks riwayat (✅ diperbaiki).** `ChatController` mencatat
    indeks awal giliran (`turnStartIndex`) dan `_lastAssistantTextFrom` hanya
    memindai entri teks asisten sejak indeks itu; giliran tanpa teks asisten
    tidak menambah pasangan riwayat dan tidak meminjam jawaban lama.
14. **Pemetaan kartu tool multi-`tool_call` (✅ diperbaiki).** `AgentEvent`
    membawa `callId` stabil; `AgentLoop` mempertahankan `id` per call;
    `ChatController` memetakan kartu lewat `toolsByCallId` dengan fallback ke
    entri tool tertunda, dan mengisi semua tool tertunda saat error/batal/
    `finally`. Beberapa `tool_call` dalam satu langkah tidak lagi meninggalkan
    spinner atau duplikat.
15. **Timeout `run_command` membunuh proses anak (✅ diperbaiki).**
    `run_command` memakai `Process.start` dan mengumpulkan stdout/stderr;
    saat timeout 90 dtk (default) seluruh process tree dibunuh
    (`taskkill /PID <pid> /T /F` di Windows; SIGTERM→SIGKILL di OS lain).
16. **Sandbox symlink & working directory (✅ diperbaiki).** `_resolve`
    menormalisasi path secara leksikal lalu me-resolve symlink/junction
    (termasuk link menggantung) untuk target dan root sebelum cek prefix;
    `EngineLocator` mencari `./bin` dan `./models` relatif direktori kerja
    serta `<folder exe>/bin` dan `<folder exe>/models` sebagai fallback saat
    dibuka dari shortcut.

---

## 8. Roadmap

| Fase | Isi | Status |
|---|---|---|
| **F0 — Spike (Opsi A)** | Flutter shell + engine sidecar + SSE chat + markdown + metrik TTFT + agent loop native tool calling + 6 tool workspace + HITL/safety guard + build Windows release | ✅ Selesai & terverifikasi |
| **F1 — Core desktop** | Daftar sesi persisten (SQLite/JSON), fork/revert/rename, i18n UI, tema terang, info versi, single-instance, tray & shortcut, drag-and-drop file ke workspace, timeout per-request. *Perbaikan §7 #10–#16 sudah selesai (17 Des 2026).* | 🔜 |
| **F2 — Model Hub & Agent lanjutan** | Unduhan model resumable + verifikasi hash, preset RAM, MCP client (stdio), skills, plugin host, tampilan pemilih backend GPU | 🔜 |
| **F3 — RAG lokal** | SQLite + embedding hash 256-dim, ingest dokumen (PDF/DOCX), Vault terenkripsi | 🔜 |
| **F4 — Voice** | `sherpa_onnx` STT/TTS/VAD via Dart FFI, pemilihan perangkat audio, mode push-to-talk/barge-in | 🔜 |
| **F5 — Distribusi** | Installer (MSIX/Inno Setup), auto-update, code signing, build & uji macOS/Linux, CI | 🔜 |
| **F6 — Host mobile (opsional)** | Peran desktop sebagai server Studio API/PIN/WebSocket untuk mobile; **belum dirancang di repo ini** | 🔜 |
