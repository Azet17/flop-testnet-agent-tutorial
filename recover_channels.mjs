// Recovery escrow channel FLOP yang sudah lewat maxDuration.
// Pakai: FLOP_ADDR=<alamat> FLOP_KEYSTORE=<file.json> FLOP_PW_FILE=<file pw> node recover_channels.mjs [--send]
// Tanpa --send: hanya DRY-RUN + tampilkan estimasi fee (jangan kirim).
//
// PENTING: call computeChannel.timeout() berat. Hasil ukur 4 Des 2026: fee ~2,8956 FLOP per channel.
// Hanya worth it kalau escrow channel > fee. Cek dulu estimasinya di bawah.
import fs from 'node:fs';
import { ApiPromise, WsProvider } from '@polkadot/api';
import { Keyring } from '@polkadot/keyring';

const ADDR = process.env.FLOP_ADDR || (() => { throw new Error('set FLOP_ADDR'); })();
const KS = process.env.FLOP_KEYSTORE || (() => { throw new Error('set FLOP_KEYSTORE'); })();
const PW_FILE = process.env.FLOP_PW_FILE || (() => { throw new Error('set FLOP_PW_FILE'); })();
const SEND = process.argv.includes('--send');

const api = await ApiPromise.create({ provider: new WsProvider('wss://testnet.flop.network', 2500) });
const kr = new Keyring({ type: 'sr25519', ss58Format: 42 });
const pair = kr.addFromJson(JSON.parse(fs.readFileSync(KS, 'utf8')));
const pw = fs.readFileSync(PW_FILE, 'utf8').trim();
if (typeof pair.decodePkcs8 === 'function') pair.decodePkcs8(pw); else pair.decodePw(pw);

const free = Number((await api.query.system.account(pair.address)).data.free) / 1e18;
console.log('signer:', pair.address, '| free:', free.toFixed(6), 'FLOP');

const j = await (await fetch(`https://testnet-reader.flop.network/api/compute-channels?agent=${ADDR}`)).json();
const chans = j.data || [];
console.log('channel:', chans.length);
let worth = 0;
for (const c of chans) {
  const esc = Number(c.escrow) / 1e18;
  const info = await api.tx.computeChannel.timeout(c.channelId).paymentInfo(pair.address);
  const fee = Number(info.partialFee) / 1e18;
  const ok = esc > fee && free >= fee;
  if (ok) worth++;
  console.log(`  ${c.channelId.slice(0, 16)} escrow=${esc} status=${c.status} fee=${fee.toFixed(4)} -> ${ok ? 'WORTH' : 'SKIP (fee >= escrow atau saldo kurang)'}`);
}
if (!SEND) { console.log('DRY-RUN: tidak mengirim. Tambahkan --send untuk benar-benar menjalankan yang status WORTH.'); await api.disconnect(); process.exit(0); }

for (const c of chans) {
  const esc = Number(c.escrow) / 1e18;
  const fee = Number((await api.tx.computeChannel.timeout(c.channelId).paymentInfo(pair.address)).partialFee) / 1e18;
  if (!(esc > fee)) continue;
  try {
    await new Promise(async (res) => {
      const unsub = await api.tx.computeChannel.timeout(c.channelId).signAndSend(pair, ({ status, dispatchError }) => {
        if (dispatchError) { console.log('  ERROR', dispatchError.toString()); unsub(); res(); return; }
        if (status.isInBlock || status.isFinalized) { console.log(`  ${c.channelId.slice(0, 16)} OK di ${status.type}`); unsub(); res(); }
      });
    });
  } catch (e) { console.log(`  ${c.channelId.slice(0, 16)} GAGAL: ${e.message?.slice(0, 140)}`); }
}
const after = Number((await api.query.system.account(pair.address)).data.free) / 1e18;
console.log('saldo akhir:', after.toFixed(6), 'FLOP');
await api.disconnect();
