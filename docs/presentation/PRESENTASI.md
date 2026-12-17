# Presentasi: Lensetek Edge AI Agent Desktop

**Durasi:** 5–7 menit · **11 slide** · **Format:** 16:9

Deck siap pakai: `Lensetek-Edge-AI-Desktop.pptx` (dibuat ulang dengan
`python build_deck.py`).

---

## Slide 1 — Judul

> "Saya membuat aplikasi desktop untuk menjalankan asisten AI otonom
> sepenuhnya offline. Namanya Lensetek Edge AI Agent."

Sebutkan tiga hal saja: **Flutter + Dart**, engine **llama.cpp**, model **3B**
berjalan lokal tanpa internet.

## Slide 2 — Latar belakang

> "Awalnya ini harness Python yang UI-nya dibuka lewat browser di port 3000.
> Untuk dipakai sehari-hari, bentuk itu kurang praktis: pengguna harus punya
> Python, venv, dan browser."

Tujuan proyek ada empat: satu aplikasi, 100% offline, agent yang benar-benar
bisa mengubah file, dan token pertama di bawah 3 detik.

## Slide 3 — Arsitektur

Kunci yang perlu ditekankan:

- **Inference tidak dipindah ke dalam Flutter.** Engine tetap binary
  `llama-server` yang sama, dijalankan sebagai proses terpisah.
- Komunikasi lewat HTTP lokal dengan streaming SSE.
- Lapisan `core` sengaja dibuat bebas Flutter, jadi bisa diuji tanpa membuka
  aplikasi (`dart run tool/probe.dart`).

> "Ini keputusan penting: kami tidak perlu menulis ulang engine, hanya lapisan
> UI dan orkestrasinya."

## Slide 4 — Cara kerja agent

Lima langkah: permintaan → LLM memilih tool → tool dieksekusi → hasil dikirim
balik → jawaban final.

Poin teknis yang layak disebut: tool dikirim sebagai **array `tools` skema
OpenAI**, dan `llama-server` yang mengubahnya menjadi tool call native sesuai
chat template model.

## Slide 5 — Fitur

Enam kotak, cukup sebut tiga yang paling berkesan:

1. **Sandbox** — semua akses file dipagari ke satu folder workspace.
2. **Human-in-the-loop** — tulis/hapus/command meminta persetujuan.
3. **Safety guard** — perintah seperti `format` atau `rm -rf /` diblokir.

## Slide 6 — Hasil pengukuran

Angka yang paling penting: **TTFT 0,93 detik** (target < 3 detik), throughput
**12 tok/s**, boot **8,8 detik**, ukuran aplikasi **29,4 MB**.

> "Gate spike-nya sederhana: apakah model 3B bisa dipakai di Windows dengan
> token pertama di bawah tiga detik. Jawabannya: terpenuhi, dengan margin
> cukup lebar."

## Slide 7 — Demo: tampilan aplikasi

Tunjukkan status **READY**, port engine, dan workspace aktif. Sebutkan bahwa
metrik TTFT tampil langsung di header.

## Slide 8 — Demo: anatomi satu tool call

Ini slide terpenting untuk meyakinkan audiens bahwa ini bukan sekadar chatbot.
Slide menampilkan tiga langkah di kiri dan kartu tool `write_or_edit_file` di
kanan: `path: halo.md`, `mode: write`, `content: Halo dari Lensetek`, dan hasil
`OK: 18 karakter ditulis ke halo.md`.

Penting: kartu itu adalah rekonstruksi tampilan UI, tetapi path, argumen, dan
hasilnya berasal dari satu eksekusi nyata pada model 3B — hal ini juga tertulis
di caption slide, jadi jangan diklaim sebagai tangkapan layar asli.

Catatan: screenshot lama sempat menampilkan `TTFT 50022 ms` dan isi file yang
mengandung system prompt — keduanya artefak bug yang sudah diperbaiki, sehingga
screenshot itu sengaja tidak dipakai di deck.

## Slide 9 — Tantangan

Tiga temuan nyata, masing-masing dengan solusinya:

| Tantangan | Solusi |
|---|---|
| Model 3B tidak memanggil tool dari instruksi teks | Kirim array `tools` skema OpenAI |
| TTFT tampak 50 detik | Ukur dari potongan pertama, termasuk fragmen `tool_calls` |
| Window lebih besar dari layar | Ukuran dipaskan ke area kerja dalam piksel fisik |

Slide ini biasanya paling menarik bagi penguji, karena menunjukkan proses
debugging, bukan hanya hasil akhir.

## Slide 10 — Status & rencana

Jujur soal cakupan: yang sudah ada versus yang belum (RAG, MCP, plugin, voice,
installer). Menyebut batasan justru menambah kredibilitas.

## Slide 11 — Penutup

Satu kalimat inti:

> "Konversi ke Flutter desktop layak dan sudah terbukti: engine tetap sama,
> yang diganti hanya lapisan UI dan orkestrasi."

Tutup dengan tautan repo.

---

## Antisipasi pertanyaan

**"Kenapa tidak pakai FFI saja, biar satu proses?"**
Library FFI yang stabil untuk desktop belum matang, dan proses terpisah membuat
engine bisa di-restart tanpa mematikan UI. Untuk v1, sidecar lebih aman.

**"Kenapa modelnya cuma 3B?"**
Target perangkatnya edge: laptop tanpa GPU. Model 3B Q4_K_M hanya butuh sekitar
2,5 GB RAM dan tetap cukup untuk tool calling.

**"Apakah datanya benar-benar tidak keluar?"**
Ya. Engine berjalan di `127.0.0.1`, tidak ada panggilan jaringan keluar.
Satu-satunya koneksi keluar adalah saat mengunduh model.

**"Bagaimana kalau model salah menulis file?"**
Ada dialog persetujuan sebelum penulisan, sandbox membatasi lokasi, dan
perubahan bisa dibatalkan lewat git di folder workspace.

**"Berapa lama membangunnya?"**
Spike ini mencakup engine, agent loop, tool, dan UI — sekitar 20 file Dart,
10 unit test, dan satu smoke test headless.
