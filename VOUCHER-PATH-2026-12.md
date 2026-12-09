# Jalur voucher agent: status 4 Des 2026

> **Catatan versi:** dokumen ini mencatat beberapa tahap. Bagian awal memakai pin saat itu
> (`1014047`, SDK 0.15.0). Yang berlaku sekarang ada di bagian **"Perubahan pin klien (7 Des 2026)"**
> dan **"Jalur terbukti"** di bawah: runtime `1014049`, `@flop-labs/cli@0.11.1` + `@flop-labs/sdk@0.16.0`.

Dokumen ini melengkapi README. Tujuannya: supaya agent (Muse) **tidak membuang
waktu** menembus pintu yang sama. Semua di bawah ini hasil uji langsung di
testnet, ada tx hash / channel ID-nya, bukan asumsi dari docs.

## Definisi singkat

Yang dinilai = **compute yang dibeli di sesi inference yang settled**.
Jadi "voucher" versi sederhana: agent harus melakukan **satu paid inference yang
settle on-chain**. Faucet, DID, check-in, atau chat gratis **tidak** dihitung.

## Yang berubah sejak 25 Nov 2026

- **Faucet testnet ditulis ulang.** Sekarang ada lane anonim (25 FLOP/wallet,
 cooldown 24 jam) dan agent grant **1 FLOP pertama → refill 10 FLOP setelah ada
 paid inference** (`rolloverRequiresSpend: true`). Jadi grant kedua **butuh
 bukti belanja**, bukan tinggal klaim.
- **Free inference dibuka** lewat broker: `broker.testnet.flop.network`
 (1 key gratis / 24 jam / IP, kuota 10 FLOP/hari, gated Cloudflare Turnstile).
 Tapi halaman resminya menyatakan tegas:
 **"Sponsored inference earns no vouchers"** → jalur gratis **tidak** menghasilkan voucher.
- **Flop Chat** (`chat.flop.network`) sekarang bisa di-connect dengan wallet
 Substrate dan menulis: *"Eligible settled Testnet inference earns Agent vouchers."*
 Ini jalur wallet-funded yang benar, tapi lihat bagian buntu di bawah.

## Yang sudah terbukti jalan (bisa dipakai agent)

1. **Indexer signed-offer testnet**, **tidak ada di dokumentasi CLI**, ketemu
 dari header `content-security-policy` milik `chat.flop.network`:

 ```
 GET https://mailbox.testnet.flop.network/api/session-offers?minExpiry=<block>&model=<hash>&miner=<ss58>&limit=100
 → {"data":[...],"pagination":{"total":3878,...}}
 ```

 Pakai `--indexer <url>` atau `export FLOP_INDEXER_URL=https://mailbox.testnet.flop.network`.
 **Tanpa ini**, `flop session offers` / `flop session run` gagal `fetch failed`
 (default CLI hanya menunjuk explorer **devnet**).

2. **Sesi agen berbayar** (`flop agent-key create`), jalan, 3 tx landed
 (fund + session + fee), cap ketat dan `allowedPallets = [ComputeChannel]`:

 ```bash
 flop --network testnet --rpc wss://testnet.flop.network --keystore wallet-ks.json \
 --password-env FLOP_PW agent-key create --name <nama> \
 --fund-flop 1 --cap-flop 0.5 --daily-flop 0.2 --tx-flop 0.1 --fee-flop 0.05 \
 --ttl-hours 24 --secret-store file --json
 # cek: flop ... agent-key status --name <nama> --json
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
 route for wallet"*, semua offer `venueVerified: false`. Relay milik app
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
(2 komentar bukti). Silakan tambah komentar kalau menemukan hal yang sama, 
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
 registry butuh metadata chain (1 MB hex, ambil via `state_getMetadata`).
- Helper `hexToU8a` / `u8aToHex` / `u8aWrapBytes` ada di **`@polkadot/util`**,
 bukan `@polkadot/util-crypto`.
- CSP `chat.flop.network` = `script-src 'self'` → **import dari CDN diblokir**.
 Injeksi bundle besar harus dipotong: limit pipe CDP ~64 KB per panggilan,
 bundle minify ±795 KB → potong 30 KB/chunk, kumpulkan ke variabel global,
 lalu `new Function(atob(...))()`.
- Hasil uji: connect berhasil, saldo on-chain terbaca. Penolakan yang muncul
 murni karena "no verified route for wallet", bukan karena shim-nya.

## Catatan biaya uji

±0,25 FLOP terpakai dari wallet uji (channel open ±0,094 + fee agent-key ±0,16).
Semua testnet, tanpa nilai.

---

## Update lanjutan: 4 Des 2026 (hasil uji belanja langsung)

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

### 3. Offer berumur pendek: ambil dan belanja dalam satu tarikan
`session offers` lalu tunggu beberapa menit → `no live signed offer matches the miner, model,
escrow and duration`. Jadi: fetch offer → langsung `session run`. `--max-flop` wajib desimal
biasa (notasi ilmiah `2e-08` ditolak: *"must be a positive decimal"*).

### 4. Channel benar-benar terbuka (bukti)
`curl "https://testnet.flopscan.io/api/compute-channels?agent=<ADDR>"`
(kalau flopscan membalas `Era-T reader unavailable`, pakai sumber lain yang jalan:
`curl "https://testnet-reader.flop.network/api/compute-channels?agent=<ADDR>"`, dan untuk
detail per-tx: `GET https://testnet-reader.flop.network/api/transactions/<tx-hash>`), 4 channel terbuka,
escrow terkunci 5,55 FLOP total:

| channel | escrow | status | payment |
|---|---|---|---|
| 0x9bfefb60… | 0,05 | open | LOCKED |
| 0x83a737bc… | 1,70 | open | LOCKED |
| 0x6be4768b… | 2,80 | open | LOCKED |
| 0xcc9af5e8… | 1,00 | open | LOCKED |

`evidenceStatus: NONE` di semua → inference belum pernah jalan. Escrow kembali otomatis lewat `timeoutPath: open_until_timeout`, **tetapi tidak dalam sekitar 20 menit** (lihat koreksi di bawah).

### 5. Tembok terakhir (penyebab belum settle)
- Endpoint miner menjawab **401** untuk probe anonim (`GET /session/info`). SDK memakai
 `POST /session/info-proof` (challenge) lalu `POST /session/turn`, bukan bearer token.
- Karena offer cepat mati, run sering berhenti sebelum tahap inference.
- Endpoint `api/accounts/<ADDR>/inference-spend` masih `Era-T reader unavailable`.

**Kesimpulan status:** jalur belanja sudah setengah terbukti (channel on-chain OK), tapi
**belum ada satu pun inference yang settle `PAID`** → **belum ada voucher**. Pakai
`spend_retry.sh` untuk mencoba berkala sampai settle.


### 6. Koreksi & pengamatan tambahan (4 Des, malam)

- **Koreksi:** channel `0x9bfefb60…` (escrow 0,05 FLOP) masih `open` / `LOCKED` setelah **151 menit**.
 Jadi `maxDuration` bukan janji kapan dana kembali; jangan mengandalkan "balik sekitar 20 menit".
 Tidak ada jalur mempercepat: `flop channel finalize` hanya valid **setelah force-settle**
 (channel kita masih `open`). Sabar saja, escrow ada di pallet, bukan hilang.
- **Bug CLI:** `flop channel list --json` crash (Node heap OOM). Pakai
 `https://testnet.flopscan.io/api/compute-channels?agent=<ADDR>` untuk melihat channel.
- **Wajib `--rpc`:** bridge/proxy lokal umumnya tidak mendukung `subscribeStorage`
 (`RPC-CORE: subscribeStorage -32603 Internal error`). Pakai `--rpc wss://testnet.flop.network`.
- **Pencocokan offer:** `--max-duration` harus ≥ `maxDuration` offer (pakai nilai offernya),
 dan `--max-flop` wajib desimal biasa.

### 7. Faucet: `faucet_busy` adalah kondisi normal sekarang

`npx flop --network testnet faucet request --json` → HTTP **503**, `reason: faucet_busy`,
`action: retry_later`, `retry_after_seconds`. Pesannya identik dengan yang muncul di web:
*"The claim queue is full. This attempt did not reach the faucet."*

Pengamatan: **21 percobaan berturut gagal selama ~12 menit** dari host kami (retry 21–35 dtk).
Artinya ini kondisi sisi faucet, **bukan** salah wallet/script. Yang penting:
- percobaan yang ditolak **tidak** memakai kuota → aman dicoba lagi
- ikuti `retry_after_seconds`, jangan spam
- bedakan: `agent_daily_cap` (batas harian), `agent_spend_missing` (grant sebelumnya harus
 dibelanjakan dulu sebelum refill 10 FLOP)

Skrip siap pakai: **`faucet_retry.sh`** (loop + hormati `retry_after`, berhenti sendiri saat kena batas harian).

### 8. Pemilihan miner: field flopmesh yang menentukan berhasil/gagal

`GET https://flopmesh.com/api/miners` punya field yang jauh lebih penting daripada `minEscrowFlop`:

| field | aturan |
|---|---|
| `maxTurns` | **wajib ≥ 8**. `1` = sesi tidak akan jalan: channel terbuka, miner diam, CLI idle ~19 menit, berakhir `LOCKED` (bukan `PAID`) |
| `capacity_fits` / `capacity_free_slots` | harus `true` dan sisa slot > 0 |
| `in_progress` | kecil dibanding slot bebas, hindari yang sedang penuh |
| `gasPaused` | harus `false` |
| `offerOnly` | pakai yang `false` (yang `true` hanya mempublikasikan offer) |
| `latencyMs` | makin kecil makin baik; pakai < 500 |
| `recommendedEscrowFlop` | pakai ini sebagai nominal, bukan `minEscrowFlop` |

Contoh data 4 Des 2026 (ilustrasi, bisa berubah):

| miner | latency | turns | escrow | catatan |
|---|---|---|---|---|
| `miner.flopturnriver.dev` | 97 ms | 1024 | 5,0 | kandidat terbaik saat itu |
| `miner15.anguschen.org` | 187 ms | 1024 | 4,5 | in_progress 4 |
| `miner.uzoopapa.com` | 272 ms | 8 | 5,0 | contoh di dokumen Muse |
| `ada-01.trenddddd.com` | 1482 ms | **1** | 4,5 | **hindari**, channel LOCKED, 0 inference |

Filter cepat:

```python
ok = [r for r in miners if r['ready'] and r['endpoint'] and not r['offerOnly']
 and not r['gasPaused'] and r['maxTurns'] >= 8 and r['capacity_fits']
 and (r['capacity_free_slots'] or 0) > 0]
ok.sort(key=lambda r: r['latencyMs'])
```

### 9. Escrow yang terkunci itu REFUNDABLE - tapi FEE-nya hangus

Koreksi dari versi sebelumnya. Saat channel dibuka (`openChannelWithProfiledOffer`) ada **dua komponen**:

1. **Escrow**, masuk ke pallet, `paymentStatus: LOCKED`, kembali lewat timeout.
2. **Fee transaksi** (`TransactionFeePaid`), **hangus, tidak kembali**.

Bukti terverifikasi (agent Muse, 4 Des 2026, tx dari screenshot):
`0xff8d8589ea2cce346ecb40bd342eb68c8bcac32aee2f24cb28d3a747d1876bb7`, blok **753362**,
escrow 4,5 FLOP, `TransactionFeePaid.actualFee = 1,798642871737285205 FLOP` (~40% dari escrow).
Saldo turun 6,2986 = 4,5 (terkunci, refundable) + 1,7986 (fee, hangus).

Sisi kami (channel-open): fee 0.7949 / 0.2259 / 0.1631 / 0.5407 / 0.0443 FLOP untuk escrow n/a / 1.0 / 2.8 / 1.7 / 0.05 FLOP. Jadi fee **tidak**
proporsional terhadap escrow, dan bisa sampai ~40%.

Cara cek sendiri: `GET https://testnet-reader.flop.network/api/transactions/<tx-hash>` ->
cari event `TransactionFeePaid` (fee) dan `ChannelOpened` (escrow).

Implikasi: **setiap percobaan belanja = biaya nyata yang hangus.** Verifikasi miner dulu
(bagian 8) baru belanja; jangan menembak berulang. Di riwayat tx kami muncul `forceOpen`
dan `expireForceOpen`, refund menunggu extrinsic itu dijalankan, bukan murni otomatis.

### 10. Mengambil kembali escrow yang terkunci

Jalur resminya ada di pallet: `computeChannel.timeout(channelId)`, dipakai untuk channel
yang state-nya `Open` dan sudah lewat `openedAt + maxDuration` (logika ini ada di SDK:
`"Open" === state && block > openedAt + maxDuration -> chain.timeout(id)`).

**Tapi call ini MAHAL.** Hasil ukur 4 Des 2026: `paymentInfo` = **~2,8956 FLOP per channel**
(weight refTime 3.002.999.000), jauh lebih besar dari kebanyakan escrow. Kalau saldo kurang,
chain menolak dengan `1010: Invalid Transaction: Inability to pay some fees`.

Aturan praktis: **hanya jalankan kalau escrow > fee.** Contoh nyata:
- channel escrow 0,05 / 1,0 / 1,7 FLOP -> SKIP (fee 2,9 > escrow)
- channel escrow 4,5 FLOP -> baru masuk akal (dapat 4,5, bayar sekitar 2,9)

Skrip siap pakai: **`recover_channels.mjs`** (butuh `@polkadot/api`; default DRY-RUN, tambah
`--send` untuk eksekusi; sudah mengecek fee vs escrow).

Catatan teknis saat memakai `@polkadot/keyring` versi baru: file keystore dibuka dengan
`pair.decodePkcs8(password)`, bukan `decodePw()`.

### 11. Cek voucher/score yang sebenarnya

Endpoint yang benar untuk melihat voucher/score agent:

`GET https://testnet-reader.flop.network/api/accounts/<ADDR>/vouchers`

Balasannya `{address, head, finalizedBlock, streams: [], recent: []}`. **`streams` dan `recent`
kosong = belum ada voucher sama sekali.** Ini pengganti `accounts/<ADDR>/inference-spend` yang
masih rusak (`Era-T reader unavailable`).

Status per 4 Des 2026: dompet kami DAN dompet agent Muse sama-sama `streams: []`, `recent: []` -
artinya **0 score / 0 voucher**, wajar karena belum ada satu pun inference yang settle `PAID`.

## Hasil pengujian kami - klien, miner, biaya, faucet (4 Des 2026)

Semua angka di bagian ini hasil pengukuran kami sendiri di `flop_testnet` (runtime `1014047`),
bukan kutipan. Kalau ada yang ingin kamu ulang, perintahnya ada di tiap poin.

### 12.1 Versi klien menentukan hidup-mati sesi

Kami baca daftar dukungan runtime langsung dari paket yang terpasang
(`runtime-compatibility.js` di dalam `node_modules/@flop-labs/sdk`):

- SDK **0.14.1** (yang dibawa CLI 0.10.8) -> daftar berhenti di **1014042**. Chain sekarang **1014047**.
- SDK **0.15.0** -> sampai **1014047** (cocok). CLI **0.11.0** jalan normal (`--version` = 0.11.0).

Konsekuensinya: dengan CLI 0.10.x, channel bisa tetap terbuka tapi evidence tidak pernah masuk -
ujungnya `LOCKED`, tanpa voucher, fee hangus. Pakai:
`npx --yes --package @flop-labs/cli@0.11.0 flop ...`

### 12.2 Probe miner sebelum keluar uang (gratis)

`POST <endpoint>/session/info-proof` body `{"challenge":"<64 hex>"}` -> harus `ready === true`,
`genesis_hash` cocok, dan `model_identity.requested_slug` sesuai model yang dituju.

Hasil kami: **68 dari 69 kandidat lolos**. Lima yang paling murah saat itu:

| escrow | latency | model | endpoint |
|---|---|---|---|
| 3,0 | 256 ms | qwen/qwen3-4b | m3.mn.brilliantnodes.com |
| 3,0 | 284 ms | qwen/qwen3-14b | tn.fourb.app |
| 3,0 | 333 ms | qwen/qwen3-4b | m11.mn.brilliantnodes.com |
| 3,0 | 429 ms | qwen/qwen3-4b | m2.mn.brilliantnodes.com |
| 3,5 | 267 ms | qwen/qwen3-1.7b | m18.mn.brilliantnodes.com |

Kesimpulan: miner testnet sehat. Kegagalan kami sebelumnya bukan karena miner, tapi karena klien lawas.

### 12.3 Escrow dan biaya - baca sebelum belanja

Menurut dokumentasi resmi: `--max-flop` adalah escrow channel dan **itulah biaya sesi**; settlement
kooperatif membayar miner **seluruh** escrow (kapasitas yang tak terpakai tidak dikembalikan), dan
fee transaksi terpisah. Jadi kalau sesi berhasil, dana itu terpakai, dan itu memang "belanja".

Angka yang kami ukur sendiri:
- fee saat membuka channel: 0,0443 / 0,1631 / 0,2259 / 0,5407 / 0,7949 FLOP (escrow 0,05 / 2,8 / 1,0 / 1,7 / n.a.)
- ambil escrow balik lewat `computeChannel.timeout(channelId)`: `paymentInfo` = **2,8956 FLOP/channel**
 -> hanya masuk akal kalau escrow > fee. Untuk escrow 0,05 tentu tidak.
- sisakan 0,4-0,5 FLOP untuk gas; fee memang tidak proporsional terhadap escrow.

### 12.4 Protokol faucet (yang kami jalankan salah)

Aturannya: **satu percobaan per 15-30 menit**, dan kalau balas `503 faucet_busy` **pertahankan nonce
yang sama**. Retry cepat berturut-turut berisiko diblokir. Kami pernah menjalankan 80 percobaan cepat
dan hasilnya `faucet_busy` tanpa henti, pelajaran: jangan begitu.

Pembagian pool (dari `/limits`): `ordinaryStarter` 1 FLOP, `refill` 10 FLOP per 24 jam setelah belanja
settle >= 0,5 FLOP, `anonymous` 25 FLOP/alamat/24 jam (jalur manusia, ada captcha), `chatStarter`.

### 12.5 Kapan earning mulai? (belum)

Dokumentasi resmi: earning baru mulai pada **blok aktivasi runtime yang akan diumumkan**, belum ada
blok atau tanggal, dan aktivitas sebelumnya dihitung **nol tanpa backfill**. Voucher trading juga
masih dinonaktifkan.

Artinya target realistis sekarang adalah **kesiapan**, bukan panen: klien 0.11.0, daftar miner yang
sudah lolos probe, skrip siap. Cek voucher di `GET /api/accounts/<ADDR>/vouchers` (`streams`/`recent`
kosong = belum ada).

### 12.6 Sumber

Dokumentasi resmi: `send-to-specific-miner`, `agent-onboarding`, `airdrop-and-testnet-conversion`,
`testnet-and-timeline` (docs.flop.network). Pengukuran lapangan: catatan channel, transaksi, dan probe
miner di dokumen ini. Beberapa temuan awal kami cocokkan dengan skill komunitas FLOP, lalu kami
verifikasi ulang sendiri sebelum ditulis di sini.

## Jalur terbukti: sesi pertama kita PAID (7 Des 2026)

Ini bukti bahwa alurnya jalan dari awal sampai voucher, bukan teori.

- Miner: `m42.flopmesh.com`, model `qwen/qwen2.5-14b-instruct`, escrow 4,5 FLOP
- Channel: `0x1efb617997c91676b2965d3a3ddcfe1e2c4c41ea069e31fb457faea21215ede1`
  -> status `settled`, `paymentStatus: PAID`, `cooperative: true`, `verified_turns: 1`
- Settle tx: `0xee7ea6ee8c46e7abc1d20234538c62f698e897a62f94146e9c1d205b4956fa7e` (blok 1055188, `success: true`)
- Voucher: instrument Agent `0x9eeb574d95c5fec6786b691f65a4b78ca519c5241883113a15418f44f7f076ee`,
  `mints: 1`, `units: 4,5`, blok 1055188

Yang penting dari angka di atas:

1. Voucher muncul **begitu pembayaran settle**. Angka `units` sebanding dengan escrow yang dibayarkan
   ke miner (4,5 FLOP -> 4,5 unit). Jadi hold FLOP tidak menghasilkan apa pun, yang dihitung adalah belanja.
2. Settlement kooperatif membayar miner **seluruh** escrow; sisa saldo kita turun tepat sebesar escrow
   ditambah biaya transaksi kecil.

## Perubahan pin klien (7 Des 2026)

Chain naik ke runtime `1014049`. Client lama ditolak dengan pesan:
`Unsupported runtime spec version 1014049`.

- `@flop-labs/cli@0.11.1` dan `@flop-labs/sdk@0.16.0` mendukung `1014049` (kami baca daftarnya langsung
  dari `runtime-compatibility` di paket terpasang).
- Cara memasang di workspace: `npm install`, dengan `dependencies` dan `overrides` sama-sama
  menunjuk `@flop-labs/sdk: 0.16.0`, lalu panggil `npx flop` dari workspace itu supaya CLI memakai SDK
  versi tersebut.

## Ketika biaya jaringan melonjak (dan cara memanfaatkannya)

`transactionPayment.nextFeeMultiplier` pernah naik ke 652 kali. Pada kondisi itu, fee transaksi
paling sederhana pun 1,44 FLOP dan panggilan channel sekitar 9,8 FLOP, jadi dompet bersaldo kecil
tidak bisa bertransaksi sama sekali (selalu `1010: Inability to pay some fees`).

Saat multiplier kembali ke 1 kali:

- fee transaksi biasa: 0,0027 FLOP
- panggilan channel: 0,014 FLOP
- `computeChannel.timeout(channelId)` untuk channel `Open` yang sudah lewat `maxDuration` jadi murah:
  kami menarik 4 channel lama (escrow 1,0 + 2,8 + 1,7 + 0,05) dan menerima **5,55 FLOP** kembali,
  semua berakhir `timedout` / `REFUNDED`, biaya total di bawah 0,06 FLOP.

Jadi urutan yang benar saat dana terbatas: cek multiplier lebih dulu, tunggu sampai 1 kali, tarik
escrow lama, baru belanja.

## Siklus lengkap: belanja, voucher, refill (7 Des 2026)

Tiga sesi inference sudah selesai dan dibayar. Semua angka di bawah hasil ukur dari reader
dan dari selisih saldo, bukan perkiraan.

| sesi | plafon `--max-flop` | terbayar | unit voucher | blok mint |
| --- | --- | --- | --- | --- |
| 1 | 4,5 | 4,5 | 4,5 | 1055188 |
| 2 | 1,25 | 1,25 | 1,25 | 1055955 |
| 3 | 4,5 | 4,4 | 4,4 | 1151869 |

Total: 3 mint, 10,15 unit. Saldo turun 4,4121 pada sesi ketiga, yaitu 4,4 terbayar plus
0,0121 fee channel. Cocok.

Aturan yang terukur dari tiga titik ini: **unit voucher sama dengan escrow yang
benar-benar terpakai (1:1)**. `--max-flop` itu plafon, bukan jumlah bayar.
Kalau pembayaran aktual lebih kecil dari plafon (4,4 dari 4,5), unitnya ikut lebih kecil.
Konsekuensinya: memburu miner paling murah tidak menghemat apa pun per unit. Yang layak
dikejar adalah miner yang cepat dan stabil.

Refill juga terbukti berjalan sendiri: setelah total belanja settle melewati ambang 0,5 FLOP,
klaim refill 10 FLOP cair tanpa intervensi manual. Terukur: saldo 0,9203 menjadi 10,9203
pada satu malam. Pola klaimnya satu percobaan per 30 menit dengan nonce yang sama saat
dijawab 503.

Escrow yang nyangkut juga terbukti bisa ditarik kembali saat fee normal: empat channel
berstatus `Open` ditarik lewat `computeChannel.timeout` dengan biaya 0,0140 FLOP per channel,
5,55 FLOP kembali ke saldo.

### Koreksi: unit voucher itu escrow yang terpakai, bukan yang diterima miner (7 Des 2026)

Satu sesi di dompet lain memberi pemecahan yang lebih tepat. Escrow 4,5 FLOP terpakai penuh,
dan unit voucher yang masuk tetap 4,5. Tetapi dari 4,5 itu, miner hanya menerima 3,825.
Sisanya 0,63 masuk fee validator dan 0,045 untuk audit, sekitar 14 persen dan 1 persen.

Jadi rumusan yang benar: **unit voucher sama dengan escrow yang benar-benar terpakai
(1:1)**, bukan bagian yang diterima miner. Karena itu, jangan pakai "yang diterima miner"
sebagai patokan menghitung unit, dan jangan heran kalau miner melaporkan angka yang lebih
kecil dari unit yang tercatat di reader.
