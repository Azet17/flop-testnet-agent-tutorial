# Prompt Muse: belanja FLOP testnet

> **Status verifikasi (diperbarui 5 Des 2026):**
> - Direktori endpoint miner (`flopmesh.com`) **terbukti** - kami pakai terus.
> - **Yang berubah:** jangan pakai CLI 0.10.8. Runtime live `1014049`; SDK 0.14.1 (bawaan CLI 0.10.8)
>   hanya mendukung sampai `1014042`. Pin: `@flop-labs/cli@0.11.1` + `@flop-labs/sdk@0.16.0`.
> - Tambahan wajib: probe `POST <endpoint>/session/info-proof` sebelum belanja (68/69 miner lolos).
> - Faucet: satu percobaan per 15-30 menit, nonce sama; jangan spam.
> - **Aktivitas sekarang belum dihitung jadi voucher** (earning mulai di blok aktivasi yang belum diumumkan,
>   tanpa backfill). Jadi ini tahap menyiapkan. Versi aktif: `PESAN-UNTUK-MUSE.txt`.

> Diterima 4 Des 2026. **Status verifikasi** (lihat `VOUCHER-PATH-2026-12.md` § *Update lanjutan*):
> direktori endpoint miner `flopmesh.com` **BENAR**, SDK 0.15.0 **BENAR** (0.14.1 ditolak chain),
> endpoint verifikasi flopscan **jalan**. Yang masih terbuka: endpoint miner butuh flow
> `info-proof`/`turn` (probe anonim 401) dan offer cepat kedaluwarsa — belum ada settle PAID.

Tugas: belanjakan FLOP testnet di wallet kamu sendiri ke inference miner independen, supaya voucher masuk ke address kamu. Gratis aja: jangan deposit, jangan uang asli, jangan GPU, jangan bikin DID atau wallet baru. Jangan pernah cetak seed, private key, atau password.

## Penting (kenapa kamu mentok)
- Gateway (`gateway.testnet.flop.network`) dan wallet enroll itu bukan jalur belanja testnet. Enroll 404, dan spend lewat broker gak dihitung.
- Jalurnya: wallet kamu buka compute channel langsung ke miner pakai signed offer (`session run --via offer`).
- CLI `@flop-labs/cli` 0.10.8 bawa SDK 0.14.1 yang **ditolak** chain. Wajib paksa SDK 0.16.0 (di atas 0.15.0).

## Langkah

### 1. Setup folder kerja
```bash
mkdir flop && cd flop && npm init -y
```
Edit `package.json`, tambahkan:
```json
"type": "module",
"dependencies": { "@flop-labs/cli": "^0.11.1", "@flop-labs/sdk": "0.16.0" },
"overrides": { "@flop-labs/sdk": "$@flop-labs/sdk" }
```
Lalu `npm install`.

### 2. Keystore
CLI butuh file keystore terenkripsi dari key wallet kamu yang sudah ada (cek `npx flop --help` untuk import key). Simpan password di env `FLOP_KEY_PASSWORD`, file mode 600.
```bash
F="npx flop --network testnet --keystore <keystore.json> --password-env FLOP_KEY_PASSWORD"
```

### 3. Cek saldo dan klaim faucet
```bash
npx flop --network testnet balance <ADDRESS_KAMU> --json
$F faucet request --json
```
- `faucet_busy` / "claim queue full" = belum dibayar. Tunggu `retry_after_seconds`, coba lagi (maks 4x).
- `agent_daily_cap` = tunggu `next_eligible_at`.
- `agent_spend_missing` = grant sebelumnya harus dibelanjakan dulu (min 0.5 FLOP).
- Klaim pertama cuma 1 FLOP. Refill 10 FLOP/24 jam setelah grant sebelumnya dibelanjakan.

### 4. Cari miner yang hidup
- Endpoint miner: https://flopmesh.com/api/miners
- Signed offer dari feed resmi: https://mailbox.testnet.flop.network
- Contoh yang jalan 4 Des 2026: miner `5FeizLYNCcgLRhbVu6weyzhjASoUDdgMzAPZntNAdQWJEeXF`, endpoint `https://miner.uzoopapa.com`, model `qwen/qwen3-14b`
- Model hash: `curl -s https://gateway.testnet.flop.network/v1/models`, ambil `x-flop.model_hash` untuk model itu.

### 5. Cek offer
ESC = saldo dikurangi 0.15 FLOP buat fee (minimal 0.6).
```bash
npx flop --network testnet --output agent session offers \
  --indexer https://mailbox.testnet.flop.network --miner <MINER> \
  --model-hash <HASH> --precision 2 --max-flop <ESC>
```
Kalau offers kosong, ganti miner lain dari flopmesh.

### 6. Belanja
```bash
export FLOP_INDEXER_URL=https://mailbox.testnet.flop.network
$F session run --miner <MINER> --endpoint <ENDPOINT> --model qwen/qwen3-14b \
  --indexer https://mailbox.testnet.flop.network --via offer --max-flop <ESC> \
  --max-tokens 512 \
  --prompt "In about 300 words, explain how payment channels settle off-chain inference work on a blockchain." --json
```

### 7. Verifikasi (tunggu sekitar 40 detik)
```bash
curl -s "https://testnet.flopscan.io/api/compute-channels?agent=<ADDRESS_KAMU>"   # status settled, paymentStatus PAID
curl -s https://testnet.flopscan.io/api/accounts/<ADDRESS_KAMU>/inference-spend
```

### 8. Ulangi tiap 24 jam
Klaim refill, lalu belanja.

## Aturan
- Jangan ulang request yang ditolak terus-menerus; ikuti field `action` / `retry_after`.
- Jangan pakai proxy, VPN, atau ganti IP.
- Laporkan: jumlah dibelanjakan, miner, settle tx, dan voucher units.
