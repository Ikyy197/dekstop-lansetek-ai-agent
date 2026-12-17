# Lensetek Edge AI Studio — Desktop

Aplikasi desktop (Flutter) untuk menjalankan agent otonom **100% lokal** dengan
model SLM 3B di atas `llama-server` (llama.cpp) sebagai sidecar process.

Ini adalah **spike Opsi A**: Flutter UI + Dart core, engine tetap binary
`llama-server` eksternal (bukan FFI). Hasil pengukuran pada mesin referensi
(Windows 11, 8 thread, 3B Q4_K_M, ctx 8192):

| Metrik | Hasil |
| --- | --- |
| Boot engine (load model) | ~7,5–9,9 s |
| **TTFT (potongan pertama)** | **~0,9–1,0 s** |
| Throughput | ~12 tok/s |
| Native tool calling | ✅ `finish_reason: tool_calls` |

Gate spike (`TTFT < 3 s` pada model 3B di Windows) **terpenuhi**.

Catatan pengukuran: TTFT dihitung dari **potongan pertama apa pun** (teks
maupun fragmen `tool_calls`). Model 3B sering memanggil tool tanpa mengeluarkan
teks, sehingga mengukur hanya teks akan membuat TTFT tampak puluhan detik.

---

## Arsitektur

```
lib/
  main.dart                     bootstrap (settings -> AppCore -> runApp)
  app.dart                      MaterialApp + NavigationRail shell
  ui/theme.dart                 tema gelap, style mono, helper path
  core/
    app_core.dart               composition root (engine, chat, models, logs)
    engine/
      engine_config.dart        konfigurasi + argumen llama-server + thread default
      engine_locator.dart       auto-discovery binary & model GGUF
      llm_engine.dart           kontrak LlmEngine, EngineStatus, ChatChunk/ToolCallDelta
      llama_server.dart         spawn proses, health poll, SSE client, kill tree
    agent/
      tool_call_parser.dart     parser tool-call teks (fallback non-native)
      workspace_tools.dart      list/read/write/edit/search/delete/run_command + safety guard
      agent_loop.dart           loop agent multi-langkah (port dari cli-agent/agent.py)
    settings/
      settings_store.dart       persistensi SharedPreferences
    models/model_info.dart      metadata GGUF (nama, ukuran)
  features/
    chat/                       ChatController + ChatScreen (streaming, tool card, HITL)
    models/                     ModelsScreen (engine, daftar GGUF, parameter)
    settings/                   SettingsScreen (bahasa, max step, auto-approve, workspace)
tool/probe.dart                 smoke test headless (tanpa build Flutter)
test/                           20 unit test (agent loop, chat controller,
                                workspace tools, parser, default config)
```

### Keputusan desain penting

1. **Native tool calling, bukan parsing teks.** Array `tools` (skema OpenAI)
   dikirim ke `POST /v1/chat/completions`; `llama-server` (tanpa mengoper
   `--jinja` eksplisit — dukungan chat template aktif secara default pada build
   yang dipakai) mengubahnya menjadi native tool calling. Ini yang membuat SLM
   3B benar-benar memanggil tool. Parser teks tetap ada sebagai fallback.
2. **Hasil tool dikirim sebagai `role: "tool"` + `tool_call_id`**, mengikuti
   protokol OpenAI, bukan diselipkan ke `role: "user"`.
3. **Streaming SSE** (`delta.content` + `delta.tool_calls` bertahap) — berbeda
   dari harness Python yang memakai `stream: false` per giliran.
4. **Human-in-the-loop.** Tulis/edit/hapus/`run_command` memunculkan dialog
   persetujuan, kecuali `auto-approve` diaktifkan di Settings.
5. **Sandbox workspace.** Semua path dinormalisasi dan symlink/junction
   di-resolve sebelum dicek terhadap root workspace; path yang keluar dari root
   ditolak. Pola perintah berbahaya (`format`, `diskpart`, `rm -rf /`,
   `del /s /q`, `mkfs`, …) diblokir sebelum eksekusi, dan `run_command` yang
   melewati timeout 90 dtk membunuh seluruh process tree.
6. **Layer core bebas Flutter**, sehingga bisa dijalankan headless lewat
   `dart run tool/probe.dart`.

---

## Prasyarat

### 1. Flutter SDK
Flutter stable ≥ 3.41 (Dart ≥ 3.11). Cek dengan `flutter --version`.

### 2. Toolchain C++ untuk build Windows
`flutter build windows` / `flutter run -d windows` memerlukan **Visual Studio
dengan workload "Desktop development with C++"**.

Bila `flutter doctor` melaporkan:

```
[!] Visual Studio - develop Windows apps (Visual Studio Community 2019 16.11.50)
    X Visual Studio is missing necessary components.
        MSVC v142 - VS 2019 C++ x64/x86 build tools
        C++ CMake tools for Windows
        Windows 10 SDK
```

pasang salah satu:

```powershell
# Opsi termudah: Build Tools 2022 (tanpa IDE, ~2–4 GB)
winget install Microsoft.VisualStudio.2022.BuildTools --override "--add Microsoft.VisualStudio.Workload.VCTools --includeRecommended --quiet"

# Atau lewat Visual Studio Installer: Modify -> centang
# "Desktop development with C++" -> Install
```

Lalu verifikasi ulang:

```powershell
flutter doctor -v
```

> Tanpa toolchain ini, semua lapisan core tetap bisa diuji lewat
> `dart run tool/probe.dart` dan `flutter test` (tidak butuh MSVC).

### 3. Binary `llama-server` dan model GGUF
Urutan pencarian binary (`EngineLocator.findBinary`):

1. variabel lingkungan `LENSETEK_LLAMA_SERVER`
2. folder aplikasi (`./llama-server.exe` di samping .exe, lalu `<folder exe>/bin`)
3. `./bin/llama-server.exe`
4. `~/.lensetek-agent/bin/llama-server.exe`
5. `PATH`

Pencarian model GGUF (`EngineLocator.findModels`, satu level per folder,
`.gguf` ≥ 1 MB): env `LENSETEK_MODELS_DIR` (bila diset, **prioritas teratas**),
folder dari path model terpilih, `./models`, folder kerja (`./`),
`<folder exe>/models`, dan `~/.lensetek-agent`.

Default yang dipakai saat ini:

```
C:\Users\<user>\.lensetek-agent\bin\llama-server.exe
C:\Users\<user>\.lensetek-agent\lensetek-edge-loop-3b-q4_k_m.gguf
```

Semua path juga bisa diubah dari tab **Models** di aplikasi.

---

## Menjalankan

```powershell
flutter pub get

# 1) Uji core tanpa build native (paling cepat)
dart run tool/probe.dart            # chat + TTFT
dart run tool/probe.dart --agent    # + native tool calling (membuat hello.md)
dart run tool/probe.dart --math     # prompt aritmetika

# 2) Unit test
flutter test

# 3) Analisis statis
flutter analyze

# 4) Aplikasi desktop (butuh toolchain C++)
flutter run -d windows
```

Argumen `llama-server` yang dipakai:

```
--model <gguf> --host 127.0.0.1 --port <port> --ctx-size <ctx>
--threads <n> --flash-attn auto --alias lensetek-local
```

Port dicoba `port..port+9`, lalu ephemeral bila semuanya terpakai. Server
dipoll `GET /health` tiap 350 ms hingga 180 s. Saat stop di Windows dipakai
`taskkill /PID <pid> /T /F` agar proses anak ikut mati.

---

## Cara pakai

1. Buka tab **Models** → pilih file `.gguf` (tombol *Tambah .gguf* bila tidak
   terdeteksi), lalu **Start engine**. Status berubah `STARTING → READY`.
2. Tab **Chat** → kirim permintaan. Metrik TTFT tampil di header setelah
   respons pertama.
3. Tab **Settings** → atur bahasa system prompt, batas langkah agent,
   *auto-approve*, dan folder workspace.
4. Aksi yang mengubah sistem akan memunculkan dialog **Persetujuan diperlukan**
   berisi detail perintah/isi file.

Contoh prompt yang sudah terbukti bekerja pada 3B:

- `Buat file catatan.md berisi ringkasan 3 poin tentang edge AI.`
- `List isi workspace saat ini.`
- `Baca README.md lalu ringkas 3 baris pertama.`

---

## Cakupan & batasan spike

Sudah ada:

- spawn/health-check/stop/restart engine, log streaming ke UI
- chat streaming SSE + markdown + metrik TTFT/total
- agent loop multi-langkah dengan circuit breaker tool identik
- native tool calling + fallback parser teks
- tool workspace: `list_dir`, `search_files`, `read_file`,
  `write_or_edit_file`, `delete_file`, `run_command`
- HITL approval + safety guard perintah
- persistensi settings + auto-discovery binary/model
- unit test (20 test, 5 berkas) + smoke test headless

Catatan kualitas model 3B (temuan saat uji end-to-end):

- Model kadang menyalin sebagian system prompt ke dalam `content` file. Prompt
  sudah diperkeras (aturan #6: `content` hanya berisi teks yang diminta) dan
  suhu default 0,4 (dapat diubah di Models), tetapi pada model sekecil ini masih
  mungkin terjadi sesekali.
- Satu giliran tool-call bisa memakan puluhan detik bila model tidak
  mengeluarkan token berhenti lalu berhenti sendiri di `max_tokens`. Karena itu
  kartu tool muncul segera setelah nama tool terdeteksi (`tool_start`), supaya
  UI tidak terlihat menggantung.

Catatan tampilan jendela:

- Ukuran jendela awal mengikuti area kerja monitor (92%), dipaskan **setelah**
  window dibuat lewat `SetWindowPos` dalam piksel fisik. Ini menghindari jendela
  lebih besar dari layar pada scaling 125%/150% dan sesi Remote Desktop.

Belum (fase berikutnya, lihat `ANALISIS-KONVERSI-FLUTTER.md`):

- RAG SQLite + embedding hash (fase 3)
- MCP stdio client, skills, plugin host (fase 2)
- voice (ASR/TTS), updater, packaging installer (fase 4–5)
- connector enterprise (Modbus/OPC-UA/HL7/DICOM, SQLCipher, RBAC, fleet OTA) —
  sengaja tidak diport

Catatan: `flutter_markdown` sudah discontinued di pub.dev; untuk produksi
migrasikan ke `flutter_markdown_plus` (API kompatibel).

---

## Presentasi proyek

Materi presentasi singkat (11 slide, 5–7 menit) ada di `docs/presentation/`:

| Berkas | Isi |
|---|---|
| `Lensetek-Edge-AI-Desktop.pptx` | deck siap pakai |
| `build_deck.py` | generator deck (`python build_deck.py`) |
| `preview_deck.py` | renderer PNG per slide untuk QA (`python preview_deck.py`) |
| `preview/` | hasil render preview (bukan pengganti PowerPoint) |
| `PRESENTASI.md` | kerangka tiap slide + catatan pembicara + antisipasi pertanyaan |
| `assets/` | screenshot aplikasi yang dipakai di deck |

