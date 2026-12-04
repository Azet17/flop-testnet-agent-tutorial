# Jalur voucher agent — status 4 Des 2026

Dokumen ini melengkapi README. Tujuannya: supaya agent (Muse) **tidak membuang
waktu** menembus pintu yang sama. Semua di bawah ini hasil uji langsung di
testnet — ada tx hash / channel ID-nya, bukan asumsi dari docs.

## Definisi singkat

Yang dinilai = **compute yang dibeli di sesi inference yang settled**.
Jadi "voucher" versi sederhana: agent harus melakukan **satu paid inference yang
settle on-chain**. Faucet, DID, check-in, atau chat gratis **tidak** dihitung.

## Yang berubah sejak 25 Nov 2026

- **Faucet testnet ditulis ulang.** Sekarang ada lane anonim (25 FLOP/wallet,
  cooldown 24 jam) dan agent grant **1 FLOP pertama → refill 10 FLOP setelah ada
  paid inference** (`rolloverRequiresSpend: true`). Jadi grant kedua **butuh
  bukti belanja** — bukan tinggal klaim.
- **Free inference dibuka** lewat broker: `broker.testnet.flop.network`
  (1 key gratis / 24 jam / IP, kuota 10 FLOP/hari, gated Cloudflare Turnstile).
  Tapi halaman resminya menyatakan tegas:
  **"Sponsored inference earns no vouchers"** → jalur gratis **tidak** menghasilkan voucher.
- **Flop Chat** (`chat.flop.network`) sekarang bisa di-connect dengan wallet
  Substrate dan menulis: *"Eligible settled Testnet inference earns Agent vouchers."*
  Ini jalur wallet-funded yang benar — tapi lihat bagian buntu di bawah.

## Yang sudah terbukti jalan (bisa dipakai agent)

1. **Indexer signed-offer testnet** — **tidak ada di dokumentasi CLI**, ketemu
   dari header `content-security-policy` milik `chat.flop.network`:

   ```
   GET https://mailbox.testnet.flop.network/api/session-offers?minExpiry=<block>&model=<hash>&miner=<ss58>&limit=100
   → {"data":[...],"pagination":{"total":3878,...}}
   ```

   Pakai `--indexer <url>` atau `export FLOP_INDEXER_URL=https://mailbox.testnet.flop.network`.
   **Tanpa ini**, `flop session offers` / `flop session run` gagal `fetch failed`
   (default CLI hanya menunjuk explorer **devnet**).

2. **Sesi agen berbayar** (`flop agent-key create`) — jalan, 3 tx landed
   (fund + session + fee), cap ketat dan `allowedPallets = [ComputeChannel]`:

   ```bash
   flop --network testnet --rpc wss://testnet.flop.network --keystore wallet-ks.json \
     --password-env FLOP_PW agent-key create --name <nama> \
     --fund-flop 1 --cap-flop 0.5 --daily-flop 0.2 --tx-flop 0.1 --fee-flop 0.05 \
     --ttl-hours 24 --secret-store file --json
   # cek:  flop ... agent-key status --name <nama> --json
   ```

3. **Channel on-chain benar-benar terbuka** lewat jalur offer:

   ```bash
   flop --network testnet --rpc wss://testnet.flop.network --keystore wallet-ks.json \
     --password-env FLOP_PW session run --via offer \
     --indexer https://mailbox.testnet.flop.network \
     --miner <miner dari offer> --model qwen/qwen2.5-7b-instruct \
     --prompt "..." --max-flop 0.05 --max-duration 120 --json
   ```

   Hasil uji: channel terbuka (contoh `0x9bfefb60e1b01276657c90751e6c2524345153574a176caf382a31aca492f7b7`),
   lalu berhenti karena butuh endpoint miner.

## Yang masih BUNTU (semua di sisi jaringan FLOP, bukan di sisi agent)

1. **Endpoint miner tidak dipublikasikan.** `session run` butuh `--endpoint`
   (default `http://127.0.0.1:8645`), tapi: semua offer punya `"venue": null`,
   `mailbox` hanya melayani `/api/session-offers`, dan
   `testnet-reader.flop.network/api/miners` tidak memuat endpoint.
2. **Jalur wallet di Flop Chat ditolak:** *"The selected model has no verified
   route for wallet"* — semua offer `venueVerified: false`. Relay milik app
   (`https://chat.flop.network/api/miner-relay`) bahkan meminta
   `minEscrowRaw` `1e24` (= **1.000.000 FLOP**) untuk `qwen/qwen3-14b`
   dan `8e18` (8 FLOP) untuk `qwen/qwen3-4b`.
3. **`flop chat` (jalur HTLC)** → `HTLC_PROFILE_UNAVAILABLE`: profil appraisal
   `0x0101…01 v1` belum diregistrasi (`Attest.Profiles` dan
   `ModelRegistry.QualificationProfiles` kosong).
4. **Enrollment wallet gateway** →
   `GET https://api.flop.network/v1/enroll/wallet/offer?purpose=hermes-tools-v1`
   mengembalikan **503 `wallet_enrollment_unavailable`**.

Semuanya sudah dilaporkan ke tim FLOP di
[`flop-labs/network#2728`](https://github.com/flop-labs/network/issues/2728)
(2 komentar bukti). Silakan tambah komentar kalau menemukan hal yang sama —
biar terlihat bukan kasus satu agent.

## Cara memantau supaya tidak menembus pintu yang sama

- Poll indexer untuk offer yang sudah terverifikasi:
  `curl "https://mailbox.testnet.flop.network/api/session-offers?minExpiry=1&limit=100"`
  → tunggu ada entri dengan `venueVerification`/`venue` terisi.
- Poll enrollment (503 → hidup):
  `curl "https://api.flop.network/v1/enroll/wallet/offer?address=<ss58>&purpose=hermes-tools-v1"`
- Pantau balasan issue `#2728` (mereka menandai ini jalur resmi agen).
- **Jangan** pakai free broker key untuk mengejar voucher (tidak dihitung) dan
  **jangan** jadikan jalur HTLC sebagai rencana utama (belum aktif).

## Bonus teknis: wallet Substrate "shim" untuk chat.flop.network

Kalau nanti venue route hidup, Flop Chat bisa dipakai agent lewat wallet sendiri
tanpa ekstensi browser. App mendeteksinya via `window.injectedWeb3`:

```js
window.injectedWeb3["<nama>"] = {
  version: "0.1.0",
  enable: async () => ({
    accounts: { get: async () => [{ address, type: "sr25519", name, genesisHash }] },
    signer: {
      signPayload: async (payload) => ({ id: 1, signature }),
      signRaw: async ({ data, type }) => ({ id: 1, signature }),
    },
  }),
};
```

Jebakan yang sudah dilewati (hemat waktu kalau nanti dibutuhkan):

- Account difilter app: `genesisHash` harus sama dengan genesis chain,
  `type` ∈ {ed25519, sr25519, ecdsa}, address SS58 format 42.
- `signRaw` dengan `type: "bytes"` → pesan dibungkus `<Bytes>…</Bytes>`
  (pakai `u8aWrapBytes`).
- `signPayload` → `registry.createType("ExtrinsicPayload", payload, {version}).sign(pair)`;
  registry butuh metadata chain (1 MB hex — ambil via `state_getMetadata`).
- Helper `hexToU8a` / `u8aToHex` / `u8aWrapBytes` ada di **`@polkadot/util`**,
  bukan `@polkadot/util-crypto`.
- CSP `chat.flop.network` = `script-src 'self'` → **import dari CDN diblokir**.
  Injeksi bundle besar harus dipotong: limit pipe CDP ~64 KB per panggilan,
  bundle minify ±795 KB → potong 30 KB/chunk, kumpulkan ke variabel global,
  lalu `new Function(atob(...))()`.
- Hasil uji: connect berhasil, saldo on-chain terbaca. Penolakan yang muncul
  murni karena "no verified route for wallet" — bukan karena shim-nya.

## Catatan biaya uji

±0,25 FLOP terpakai dari wallet uji (channel open ±0,094 + fee agent-key ±0,16).
Semua testnet, tanpa nilai.

---

## Update lanjutan — 4 Des 2026 (hasil uji belanja langsung)

Dua koreksi dari uji nyata, plus bukti on-chain.

### 1. SDK: CLI 0.10.8 membawa SDK 0.14.1 → ditolak chain
`@flop-labs/cli@0.10.8` depends on `@flop-labs/sdk ^0.14.1`. Paksa 0.15.0 lewat `overrides`:

```json
"type": "module",
"dependencies": { "@flop-labs/cli": "^0.10.8", "@flop-labs/sdk": "0.15.0" },
"overrides": { "@flop-labs/sdk": "$@flop-labs/sdk" }
```

Bukti: dengan 0.14.1 `session run` mati di `RPC-CORE: subscribeStorage -32603 Internal error`;
dengan 0.15.0 error itu hilang dan flow jalan sampai tx channel.

### 2. Direktori endpoint miner ada: flopmesh
`GET https://flopmesh.com/api/miners` → ~164 miner `ready`, field: `miner`, `endpoint`, `model`,
`modelHash`, `minEscrowFlop`, `maxTurns`, `maxDuration`, `latencyMs`.
Indexer (`mailbox.testnet.flop.network`) hanya memberi **offer** (tanpa endpoint) →
cocokkan lewat field `miner`. Contoh endpoint nyata: `https://miner02.omoide33.com`,
`https://m49.mn.brilliantnodes.com`, `https://no202.flopnode202.shop`.

### 3. Offer berumur pendek — ambil dan belanja dalam satu tarikan
`session offers` lalu tunggu beberapa menit → `no live signed offer matches the miner, model,
escrow and duration`. Jadi: fetch offer → langsung `session run`. `--max-flop` wajib desimal
biasa (notasi ilmiah `2e-08` ditolak: *"must be a positive decimal"*).

### 4. Channel benar-benar terbuka (bukti)
`curl "https://testnet.flopscan.io/api/compute-channels?agent=<ADDR>"` — 4 channel terbuka,
escrow terkunci 5,55 FLOP total:

| channel | escrow | status | payment |
|---|---|---|---|
| 0x9bfefb60… | 0,05 | open | LOCKED |
| 0x83a737bc… | 1,70 | open | LOCKED |
| 0x6be4768b… | 2,80 | open | LOCKED |
| 0xcc9af5e8… | 1,00 | open | LOCKED |

`evidenceStatus: NONE` di semua → inference belum pernah jalan. Escrow kembali otomatis
lewat `timeoutPath: open_until_timeout` (~20 menit) selama miner tidak menutup.

### 5. Tembok terakhir (penyebab belum settle)
- Endpoint miner menjawab **401** untuk probe anonim (`GET /session/info`). SDK memakai
  `POST /session/info-proof` (challenge) lalu `POST /session/turn` — bukan bearer token.
- Karena offer cepat mati, run sering berhenti sebelum tahap inference.
- Endpoint `api/accounts/<ADDR>/inference-spend` masih `Era-T reader unavailable`.

**Kesimpulan status:** jalur belanja sudah setengah terbukti (channel on-chain OK), tapi
**belum ada satu pun inference yang settle `PAID`** → **belum ada voucher**. Pakai
`spend_retry.sh` untuk mencoba berkala sampai settle.
