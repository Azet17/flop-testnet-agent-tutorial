#!/usr/bin/env python3
"""Klaim faucet FLOP testnet (agent lane) dengan RETRY otomatis.

Masalah yang ditangani: page/endpoint sering membalas
"The claim queue is full. This attempt did not reach the faucet."
Itu transient — antrean sponsor penuh sesaat. Percobaan yang GAGAL seperti itu
tidak memakai kuota, jadi aman dicoba ulang berkala sampai masuk.

Pemakaian:
  python3 claim_retry.py                 # dry-run: sign + tampilkan, TIDAK mengirim
  python3 claim_retry.py --send          # benar-benar klaim, retry sampai berhasil
  python3 claim_retry.py --send --interval 120 --max-minutes 90

Catatan:
  - Nonce WAJIB string JSON (angka -> HTTP 401).
  - Mengirim dari mesin ini memakai kuota IP mesin ini (3 grant/hari per IP).
    Kalau mesin dipakai bersama, lebih baik serahkan tombol klaim ke manusia,
    atau pakai --send hanya kalau host memang punya kuota.
  - Mnemonic/seed tidak pernah dicetak.
"""
import argparse
import json
import secrets
import ssl
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

import sr25519
from substrateinterface import Keypair

HERE = Path(__file__).resolve().parent
GENESIS = "0x918abd58fb16306b30ef3886514cfaebffecb4de43e82b6f8ec4795c43cfd800"
ENDPOINT = "https://faucet.flop.network/v1/testnet/agent-claims"

SLEEP_QUEUE_ADVICE = (
    "halaman faucet juga punya tombol 'Notify me of new claims' kalau mau nunggu pasif."
)


def build_body(addr, kp):
    nonce = int(time.time() * 1000) + secrets.randbelow(1000)
    msg = f"flop-faucet-agent/v1|{GENESIS}|{addr}|{nonce}".encode("utf-8")
    sig = kp.sign(msg)
    assert sr25519.verify(sig, msg, kp.public_key), "verifikasi lokal gagal"
    body = json.dumps({"address": addr, "nonce": str(nonce), "signature": "0x" + sig.hex()})
    return nonce, len(msg), body


def attempt(body):
    req = urllib.request.Request(
        ENDPOINT, data=body.encode(), method="POST",
        headers={"content-type": "application/json", "user-agent": "flop-agent/1.0"},
    )
    try:
        with urllib.request.urlopen(req, timeout=180, context=ssl.create_default_context()) as r:
            return r.status, r.read().decode()[:800]
    except urllib.error.HTTPError as e:
        try:
            return e.code, e.read().decode()[:800]
        except Exception:
            return e.code, ""
    except Exception as e:
        return 0, f"NO REPLY ({type(e).__name__})"


def classify(status, text):
    t = text.lower()
    # urutan penting: teks cooldown harus dicek lebih dulu daripada status 429,
    # karena 429 bisa berarti "IP sudah klaim" (terminal) atau "queue penuh" (retry).
    if any(k in t for k in ("funded recently", "cooldown", "already granted", "already claimed")):
        return "cooldown"
    if "queue" in t:
        return "queue"
    if status in (429, 502, 503) or status == 0:
        return "queue"
    if 200 <= status < 300:
        return "ok"
    return "other"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--send", action="store_true", help="benar-benar kirim (default: dry-run)")
    ap.add_argument("--wallet", default=str(HERE / "wallet.json"))
    ap.add_argument("--interval", type=int, default=150, help="detik antar percobaan (default 150)")
    ap.add_argument("--max-minutes", type=int, default=90, help="batas total menunggu (default 90)")
    a = ap.parse_args()

    w = json.loads(Path(a.wallet).read_text())
    addr = w["address"]
    kp = Keypair.create_from_mnemonic(w["mnemonic"], ss58_format=42)
    assert kp.ss58_address == addr, "alamat wallet tidak cocok"

    nonce, nbytes, body = build_body(addr, kp)
    print(f"address : {addr}")
    print(f"message : {nbytes} byte  (flop-faucet-agent/v1|…|{addr[:8]}…|{nonce})")
    if not a.send:
        print("MODE    : dry-run (tidak ada request dikirim)")
        print("jalankan dengan --send untuk benar-benar klaim.")
        return

    deadline = time.time() + a.max_minutes * 60
    tries = 0
    while True:
        tries += 1
        nonce, _, body = build_body(addr, kp)
        status, text = attempt(body)
        kind = classify(status, text)
        stamp = time.strftime("%H:%M:%S")
        print(f"[{stamp}] percobaan {tries}: http {status} -> {kind} :: {text.strip()[:200]}")
        if kind == "ok":
            print("\n✅ KLAIM MASUK. Langkah berikutnya:")
            print("   1. verifikasi saldo on-chain (jangan lapor sebelum saldonya terlihat)")
            print("   2. simpan backup wallet — grant dan pembelian inference harus dari wallet ini")
            return
        if kind == "cooldown":
            print("\nℹ️  Sudah kena cooldown/kuota. Berhenti — jangan spam.")
            print("   " + SLEEP_QUEUE_ADVICE)
            return
        if time.time() + a.interval > deadline:
            print(f"\n⏳ Batas waktu ({a.max_minutes} menit) habis setelah {tries} percobaan. "
                  "Coba lagi nanti; antrean biasanya mengosong lagi.")
            print("   " + SLEEP_QUEUE_ADVICE)
            return
        time.sleep(a.interval)


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        sys.exit(130)
