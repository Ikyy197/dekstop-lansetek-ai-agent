# Analisis: Konversi `local-agent-harness` → Desktop App Flutter

**Tanggal:** 16 Desember 2026
**Repo acuan:** https://github.com/lensetek-int/local-agent-harness (MIT)
**Lingkungan lokal:** Windows, Flutter 3.41.9 (stable), Dart 3.11.5, Python 3.12.10, Git 2.53

---

## 1. Ringkasan Eksekutif

**Jawaban singkat: BISA, dan secara arsitektur justru relatif mudah.**

Alasannya: aplikasi ini **sudah** berarsitektur "backend lokal + UI web". Semua inference jalan di proses terpisah (`llama-server.exe`) yang berkomunikasi lewat HTTP OpenAI-compatible. Artinya, Flutter tidak perlu "memindahkan AI ke dalam Flutter" — Flutter cukup menggantikan lapisan UI + orkestrasi, sementara engine tetap binary `llama-server` yang sama.

| Aspek | Penilaian |
|---|---|
| Kelayakan teknis | ✅ Tinggi — semua komponen punya padanan matang di Dart/Flutter |
| Kualitas UX | ✅ Meningkat signifikan (native window, tray, drag-drop, tanpa browser) |
| Risiko utama | ⚠️ Sistem plugin (Python + HTML panel) & voice barge-in (AEC) |
| Estimasi (UI + core Dart) | 8–12 minggu untuk 1 developer |
| Estimasi (jalur cepat: Flutter shell + Python sidecar) | 3–4 minggu |
| Lisensi | ✅ MIT — bebas diporting dengan atribusi |

**Rekomendasi:** pendekatan **hibrida bertahap** — Flutter sebagai UI + core Dart, `llama-server` tetap sebagai sidecar binary, dan plugin lama dijalankan lewat WebView/Python-host selama masa transisi (lihat §5 Opsi A).

---

## 1a. Hasil Spike Opsi A (SUDAH DIVERIFIKASI)

Spike di direktori ini sudah diimplementasikan dan diukur pada mesin ini
(Windows 11, 8 thread, model `lensetek-edge-loop-3b-q4_k_m.gguf`, ctx 8192):

| Uji | Hasil |
|---|---|
| Spawn `llama-server` + health poll | ✅ siap 7,5–9,9 s |
| TTFT (potongan pertama) | ✅ **849–1044 ms** (gate: < 3 s) |
| Throughput | ~12 tok/s |
| Native tool calling (`tools` array OpenAI) | ✅ `finish_reason: tool_calls` |
| Agent membuat file dari instruksi | ✅ isi file tepat sesuai permintaan |
| Sandbox path + safety guard perintah | ✅ unit test |
| Circuit breaker tool berulang | ✅ unit test |
| `flutter analyze` / `flutter test` | ✅ 0 issue / 20 test lulus |
| Build Windows (debug & release) | ✅ 29,4 MB |

**Temuan penting yang mengubah rancangan:**

1. Model 3B **tidak** memanggil tool bila hanya diberi instruksi format teks di
   system prompt. Tool harus dikirim sebagai array `tools` (skema OpenAI) agar
   `llama-server` mengubahnya menjadi native tool calling lewat chat template
   (spawn tidak mengoper `--jinja` secara eksplisit — build yang dipakai
   mengaktifkannya secara default). Ini berbeda dari asumsi awal yang
   mengandalkan parsing tag `<tool_call>`; parser teks kini hanya berfungsi
   sebagai fallback.
2. Hasil tool harus dikirim sebagai pesan `role: "tool"` + `tool_call_id`.
3. TTFT wajib diukur dari potongan pertama (termasuk fragmen `tool_calls`),
   bukan dari token teks pertama.
4. Build Windows memerlukan workload "Desktop development with C++" **dan**
   symlink support (Developer Mode) untuk plugin dengan kode native.

---

## 2. Peta Arsitektur Repo (hasil pembacaan kode)

Total: **51 file Python ≈ 23.000 baris**, **7 file HTML ≈ 13.100 baris**. Tanpa framework berat (Flask/FastAPI tidak dipakai — murni `http.server` stdlib).

```
local-agent-harness/
├── app.py                    218 KB  Edge AI Studio (server :3000) + index.html inline
├── index.html                172 KB  UI Studio (vanilla JS)
├── rag_engine.py              19 KB  RAG SQLite + embedding hash 256-dim (NumPy)
├── safety_guard.py             7 KB  HITL actuation interlock + audit log
├── download_models.py         13 KB  Downloader HuggingFace (resume/progress)
├── cli-agent/                        Lean Agent Harness v0.4.0
│   ├── main.py                99 KB  CLI (prompt_toolkit) + entrypoint --gui
│   ├── agent.py               39 KB  Agent loop, tool-call parser, effort, trimming
│   ├── tools_fs.py            28 KB  File/shell tools + ekstraksi PDF/DOCX
│   ├── mcp_client.py          19 KB  MCP stdio JSON-RPC client
│   ├── server_manager.py       8 KB  Spawn/health/stop llama-server + Multi-LoRA
│   ├── config.py              26 KB  Discovery model, registry LoRA, paths
│   ├── session_manager.py     18 KB  Sesi chat, fork/revert/rename
│   ├── plugin_manager.py      17 KB  Katalog & installer plugin dari GitHub
│   ├── skills_manager.py      11 KB  Skill lokal (SKILL.md)
│   ├── scheduler.py           10 KB  /loop, task berkala
│   ├── web_search.py           7 KB  Scraping Bing/Google headless
│   ├── hf_hub.py              20 KB  HF search/download pause-resume
│   └── i18n.py                35 KB  EN / ID / CN
├── plugins/
│   ├── webui/                 99 KB server + 158 KB index.html (Web Workspace)
│   ├── tutor-mode/            engine + panel.html 50 KB
│   ├── accounting-ledger/     engine + panel.html 73 KB
│   ├── iot-studio/            engine + panel.html 37 KB (pyserial + arduino-cli)
│   ├── trading-desk/          engine + panel.html 45 KB
│   └── playwright-search/     scraper Chromium
├── usecase/                   TS/Node contoh integrasi agent
├── converter/ training/ audit_moe/ reports/   ← tooling riset, BUKAN runtime app
└── Dockerfile, install.ps1/sh, start.bat
```

### Alur runtime saat ini

```
Browser (index.html / webui)
   │  HTTP fetch + polling job events
   ▼
Python HTTP server (app.py :3000  atau  webui/server.py :8081+1)
   │  subprocess + HTTP proxy
   ├──► llama-server.exe  (GGUF, OpenAI API, Multi-LoRA)   ← inti inference
   ├──► SQLite  (knowledge_rag.db, sesi, ledger, tutor)
   ├──► MCP servers (stdio JSON-RPC, proses anak)
   ├──► whisper.cpp / Kokoro ONNX / edge-tts  (voice)
   └──► filesystem & shell (tools agent)
```

**Implikasi kunci:** batas antarmuka antara UI dan "otak" aplikasi sudah berupa **HTTP + JSON**, bukan panggilan Python internal. Ini yang membuat porting ke Flutter masuk akal.

---

## 3. Inventaris Fitur → Padanan Flutter/Dart

| Fitur repo | Implementasi sekarang | Padanan Flutter/Dart | Kesulitan |
|---|---|---|---|
| Chat & streaming | `stream:false` + polling event | `dio`/`http` + SSE dari llama-server (`stream:true`) | 🟢 Mudah |
| Markdown + blok ` thinking` | renderer JS custom XSS-safe | `flutter_markdown` / `markdown_widget` + `flutter_highlight` | 🟢 Mudah |
| File explorer / editor | HTML + fetch API | `flutter_treeview`, `code_text_field`, `file_selector` | 🟢 Mudah |
| Agent loop + tool calling | `agent.py` (JSON + XML fallback parser) | Port logika ke Dart service (≈600 baris) | 🟡 Sedang |
| FS/shell tools | `tools_fs.py` | `dart:io` (`File`, `Process.run`) | 🟢 Mudah |
| Ekstraksi PDF/DOCX | `pypdf`, `python-docx` | `syncfusion_flutter_pdf`/`pdf_text`, `archive`+`xml` | 🟡 Sedang |
| MCP client (stdio JSON-RPC) | `mcp_client.py` | `Process.start` + `LineSplitter` JSON-RPC, atau paket `mcp_dart` | 🟡 Sedang |
| Skills (SKILL.md) | folder + frontmatter | Port parser (YAML frontmatter) | 🟢 Mudah |
| RAG SQLite + embedding hash | NumPy 256-dim + cosine | `sqlite3` + `Float32List` (matematika vektor murni) | 🟢 Mudah |
| Session manager | JSON file | `drift`/`sqlite3` atau JSON + `path_provider` | 🟢 Mudah |
| Model downloader HF | `urllib` + progress | `dio` + `RandomAccessFile` (resume Range) | 🟢 Mudah |
| Runtime llama-server | spawn `.exe` + health check | `Process.start` + `HttpClient` health check | 🟢 Mudah |
| Multi-LoRA | argumen `--lora-scaled` | sama, hanya argumen proses | 🟢 Mudah |
| i18n EN/ID/CN | `i18n.py` (35 KB) | `flutter_localizations` + ARB, atau map JSON | 🟢 Mudah |
| Voice STT/TTS/VAD | whisper.cpp + Kokoro + Piper + edge-tts | **`sherpa_onnx`** (Win/macOS/Linux: Whisper, Kokoro, Piper, Silero VAD, streaming ASR) | 🟡 Sedang |
| Barge-in (auto-sela) | Web Audio `getUserMedia` (AEC bawaan browser) | `record` + VAD, AEC via `flutter_webrtc` atau push-to-talk | 🔴 Sulit |
| Web search headless | scraping Bing/Google | `http` + parser HTML (`html`) | 🟡 Sedang |
| Plugin system | Python engine + HTML panel | **tidak ada padanan 1:1** → lihat §5 | 🔴 Sulit |
| Safety/HITL | `safety_guard.py` + audit SQLite | Port langsung (≈200 baris) | 🟢 Mudah |
| Auto-update | `version.json` + raw GitHub | `auto_updater` / unduh MSIX | 🟡 Sedang |
| OpenAI-compatible server | `app.py` `/v1/*` | **opsional** — bisa dipertahankan via `shelf` | 🟢 Mudah |

---

## 4. Fakta Penting yang Menguntungkan

1. **Tidak ada dependensi ML Python yang berat di jalur utama.** Embedding RAG ternyata **hash deterministik 256-dimensi** (`hashlib.md5/sha256` → vektor), bukan model neural. Bisa diporting ke Dart dalam ~50 baris tanpa NumPy.
2. **Tidak ada ORM/framework.** SQLite dipakai langsung → `sqlite3` + `sqlite3_flutter_libs` sudah cukup.
3. **Chat per-turn non-streaming.** `agent.py` memakai `stream: False`, lalu UI polling. Artinya kompleksitas streaming belum ada, dan di Flutter justru bisa **ditingkatkan** (SSE langsung).
4. **Semua model diunduh on-demand.** Binary aplikasi tetap kecil (±40 MB), bobot GGUF (0.5–7 GB) diunduh saat pertama pakai — pola yang sama mudah direplikasi.
5. **`sherpa_onnx` 2.0.4** mendukung Windows x64/macOS/Linux untuk Whisper ASR, Kokoro & Piper TTS, Silero VAD, streaming ASR, dan keyword spotting. Ini menggantikan 3 engine voice sekaligus.
6. **Lisensi MIT** untuk kode; model Apache-2.0/MIT. Porting komersial diperbolehkan (konektor enterprise tetap proprietary — jangan diporting).

---

## 5. Tiga Opsi Konversi

### Opsi A — Flutter UI + Core Dart, `llama-server` sebagai sidecar ⭐ **Direkomendasikan**

```
┌──────────────────────── Flutter Desktop (Dart) ────────────────────────┐
│ UI: Chat · Workspace · Explorer · Settings · Models · Plugins · Voice   │
│                                                                         │
│ core/     AgentOrchestrator · ToolRegistry · SafetyGuard · SessionStore │
│           McpClient(stdio) · RagEngine(SQLite+hash) · SkillManager      │
│ engine/   LlamaServerProcess(spawn/health/LoRA) · HfDownloader          │
│           SherpaVoice(STT/TTS/VAD)                                      │
└───────────────┬──────────────────────────┬──────────────────────────────┘
                │ HTTP (OpenAI API)        │ stdio JSON-RPC
                ▼                          ▼
        llama-server.exe            MCP servers (fetch, playwright, ...)
        + GGUF models               + plugin host (opsional, Python)
```

- **Reuse:** engine inference, model GGUF, protokol MCP, konsep skill/plugin.
- **Rewrite:** seluruh logika Python → Dart (≈6–8 ribu baris efektif).
- **Plugin:** tahap 1 jalankan panel HTML lama via `webview_windows` yang menunjuk ke *plugin host* Python kecil; tahap 2 tulis ulang plugin terpopuler secara native.
- **Estimasi:** 8–12 minggu (1 dev), 5–7 minggu (2 dev).

### Opsi B — Flutter sebagai "shell" tipis di atas backend Python yang ada

- Backend Python di-package (PyInstaller / embeddable Python) → Flutter hanya UI, bicara ke `http://127.0.0.1:3000`.
- **Reuse:** 100% backend + seluruh panel plugin (WebView).
- **Estimasi:** 3–4 minggu.
- **Kekurangan:** distribusi +60–100 MB, dua proses, packaging Python di Windows rapuh (numpy/onnxruntime/pypdf), dan UI plugin tetap terasa "web".

### Opsi C — Embed llama.cpp langsung via FFI (tanpa `llama-server`)

- `llama_cpp_dart` stabil 0.2.2 mendukung Windows/Linux/macOS; versi 0.9 (rewrite) **khusus mobile/macOS**.
- Kelebihan: satu proses, startup lebih mulus.
- Kekurangan: kehilangan fitur `llama-server` (continuous batching, hot-swap LoRA, `/v1/embeddings`, multimodal mtmd), risiko API tidak stabil.
- **Estimasi:** Opsi A + 4–6 minggu, risiko tinggi. **Tidak disarankan untuk v1.**

### Perbandingan

| Kriteria | A (Dart core) | B (Python sidecar) | C (FFI) |
|---|---|---|---|
| Waktu ke rilis | 8–12 mg | **3–4 mg** | 12–18 mg |
| Ukuran installer | **±40 MB** | ±100–150 MB | ±45 MB |
| Native feel | ✅ | ⚠️ | ✅ |
| Reuse kode lama | 60% | **95%** | 50% |
| Risiko teknis | Sedang | **Rendah** | Tinggi |
| Jalur ke mobile | ✅ | ❌ | ✅ |
| Plugin lama | WebView/host | **Langsung** | Rewrite |

---

## 6. Detail Teknis Komponen Kritis

### 6.1 Engine inference (paling mudah)
Pola yang sudah terbukti di `server_manager.py` tinggal diporting:

```dart
final proc = await Process.start(exe, [
  '--model', modelPath, '--port', '8081', '--ctx-size', '8192',
  '--threads', '4', '--flash-attn', 'auto',
  '--lora-scaled', '$loraPath:0.8',
]);
// tunggu GET /health == 200, lalu stream POST /v1/chat/completions
```
Yang perlu dijaga: pembersihan proses zombie saat app crash (di Windows: `taskkill /F /IM llama-server.exe` saat startup), dan port dinamis bila 8081 terpakai.

### 6.2 Agent loop
Port `agent.py` apa adanya: system prompt ±600 token, tool schema OpenAI, fallback parser XML `<tool_call>`, batas `max_steps`, trimming konteks, level effort. Ini bagian yang **paling sensitif terhadap perilaku model 3B** — jangan diubah sekaligus; port 1:1 dulu, optimasi belakangan.

### 6.3 Voice & barge-in (risiko tertinggi)
- **STT/TTS/VAD:** `sherpa_onnx` — model yang dipakai berubah format (ONNX, bukan GGML whisper.cpp / Kokoro `voices-v1.0.bin`), jadi perlu unduhan model baru (±100–300 MB). Ukuran total mirip.
- **Barge-in:** browser memberi **echo cancellation otomatis** lewat `getUserMedia`; di native tidak. Opsi:
  1. `flutter_webrtc` untuk AEC/NS/AGC lokal (paling dekat perilaku sekarang),
  2. push-to-talk sebagai fallback aman,
  3. asumsi pengguna memakai headset.
- Rekomendasi: kirim voice sebagai **fase terpisah** setelah chat stabil, dengan mode "headset" default.

### 6.4 Plugin (keputusan produk, bukan teknis)
Panel plugin adalah HTML 37–73 KB + `server_api.py`. Tiga strategi:

| Strategi | Biaya | Hasil |
|---|---|---|
| WebView ke plugin host Python | Rendah (1–2 mg) | Cepat, tapi tetap butuh Python |
| Rewrite native 4 plugin | 3–5 mg/plugin | Paling baik, mahal |
| Kontrak plugin baru (Dart/JSON-RPC) | 2–3 mg untuk SDK | Ekosistem jangka panjang |

Saran: pertahankan **kontrak `plugin.json`** (id, entry, ui, permissions) agar katalog GitHub yang sudah ada tetap kompatibel; tambahkan `runtime: "dart" | "web"` supaya plugin baru bisa native.

### 6.5 RAG
Port langsung: chunk 450/overlap 60, hash embedding 256-dim (MD5→index, SHA256→subword sign), cosine via `Float32List`, simpan BLOB di SQLite, FTS5 sebagai fallback. Tidak ada model embedding yang perlu diunduh — ini keunggulan besar.

### 6.6 Packaging & distribusi (Windows dulu)
- `flutter_distributor` + Inno Setup / MSIX.
- Auto-update: `auto_updater` (macOS/Win) atau unduh ZIP + restart.
- **Code signing wajib** untuk menghindari SmartScreen (biaya sertifikat EV/OV).
- Struktur folder data: `%APPDATA%\Lensetek\{models,bin,plugins,db}` — samakan dengan `~/.lensetek-agent` agar migrasi mulus.

---

## 7. Risiko & Mitigasi

| Risiko | Dampak | Mitigasi |
|---|---|---|
| AEC barge-in di native | Tinggi | Fase terpisah; `flutter_webrtc`; fallback push-to-talk |
| Perubahan format model voice | Sedang | Unduh ulang otomatis saat migrasi; deteksi versi model |
| Perilaku 3B berubah saat port agent loop | Tinggi | Port 1:1 + golden test dari 300 skenario di `reports/` |
| Plugin Python tidak bisa jalan di Dart | Sedang | WebView host sementara + roadmap rewrite |
| Packaging Python (Opsi B) | Sedang | PyInstaller one-folder + hidden imports; atau embeddable Python |
| Code signing / SmartScreen | Sedang | Sertifikat OV/EV; mulai dari internal distribution |
| WebView2 runtime belum terpasang | Rendah | `webview_windows` auto-download runtime |
| Model 7B di RAM 8 GB | Rendah | Batasi default 3B; tampilkan peringatan RAM |

---

## 8. Roadmap yang Diusulkan

| Fase | Isi | Durasi (1 dev) | Gate |
|---|---|---|---|
| **0. Spike** | Flutter shell + spawn `llama-server` + chat streaming + markdown | 1 mg | 3B jalan di Windows, <3 s first token |
| **1. Core Chat** | Workspace, session, settings, i18n, model manager, downloader | 3 mg | Bisa dipakai harian |
| **2. Agent** | Tool registry, FS/shell, safety/HITL, MCP client, skills | 3 mg | Tool-call 3B stabil |
| **3. RAG** | SQLite + hash embedding + ingest PDF/DOCX + UI dokumen | 1,5 mg | Retrieval <5 ms |
| **4. Voice** | sherpa_onnx STT/TTS/VAD, mode headset, lalu barge-in | 3 mg | Latensi <800 ms |
| **5. Plugins** | Kontrak plugin, WebView host, rewrite 2 plugin prioritas | 3–5 mg | Katalog lama tetap jalan |
| **6. Distribusi** | Installer, auto-update, signing, tray, single-instance | 1,5 mg | Rilis internal |

Total **±13 minggu** untuk satu developer, bisa dipangkas ke **±7 minggu** dengan 2 dev (UI dan core paralel).

---

## 9. Rekomendasi Akhir

1. **Lakukan.** Porting ke Flutter layak secara teknis maupun produk; batas HTTP yang sudah ada membuat risiko jauh lebih rendah daripada rewrite aplikasi desktop biasa.
2. **Pilih Opsi A**, tetapi **jangan port plugin di awal**. Rilis v1 dengan chat + agent + RAG + model manager; plugin menyusul.
3. **Pertahankan `llama-server`** sebagai binary eksternal. Jangan tergoda FFI di v1 — fitur LoRA/multimodal/embeddings akan hilang.
4. **Port agent loop 1:1** dan buat regression harness dari `reports/` (300 skenario) sebelum menyentuh prompt.
5. **Voice = fase terpisah**, dengan mode headset sebagai default agar barge-in tidak menjadi blocker rilis.
6. **Simpan `app.py`/`cli-agent` sebagai referensi** di `_reference/` (tidak di-build) untuk oracle perilaku dan migrasi data.

---

## 10. Lampiran

### A. Endpoint backend yang sudah ada (kontrak acuan)
```
GET  /v1/models                      daftar model
POST /v1/chat/completions            chat (stream & non-stream)
GET  /api/state                      snapshot state agent
POST /api/chat                       mulai job → job_id
GET  /api/events?job_id&after        polling event job
POST /api/approve                    approval tool berbahaya
GET  /api/files?path                 list direktori workspace
GET  /api/file?path                  baca file
POST /api/file                       tulis file
GET  /api/plugins                    katalog & status plugin
POST /api/plugins/install|uninstall
GET  /api/models/hf/search|files|download_status
POST /api/models/hf/download|pause|resume|cancel
POST /api/projects/browse|open|remove
GET  /api/session/messages | /api/sessions/export
POST /api/settings | /api/loras/* | /api/sessions/*
```

### B. Paket Flutter yang relevan
`dio`, `http`, `sqlite3`, `sqlite3_flutter_libs`, `drift`, `path_provider`,
`file_selector`, `desktop_drop`, `url_launcher`, `window_manager`, `tray_manager`,
`launch_at_startup`, `single_instance`, `flutter_markdown`, `markdown_widget`,
`flutter_highlight`, `flutter_treeview`, `code_text_field`, `syncfusion_flutter_pdf`
(atau `pdf_text`), `archive`, `xml`, `sherpa_onnx`, `record`, `audioplayers`,
`flutter_webrtc`, `webview_windows`, `flutter_distributor`, `msix`, `auto_updater`.

### C. Catatan lisensi
Kode repo: MIT. Bobot model: Apache-2.0/MIT. Konektor enterprise (Modbus/OPC-UA/HL7/DICOM,
SQLCipher, RBAC, fleet OTA) **tidak** open-source — jangan diporting tanpa lisensi komersial.
