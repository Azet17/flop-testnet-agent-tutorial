#!/usr/bin/env bash
# Loop sabar: belanja FLOP testnet ke miner independen sampai inference benar-benar SETTLE.
#
# Kenapa loop: offer miner berumur sangat pendek (detik–menit), dan saldo bisa
# sedang terkunci di channel yang belum settle. Loop ini menunggu lalu mencoba lagi.
#
# Konfigurasi (isi dulu):
export FLOP_ADDR="${FLOP_ADDR:?set FLOP_ADDR ke alamat wallet kamu (SS58)}"
export FLOP_KEYSTORE="${FLOP_KEYSTORE:?set FLOP_KEYSTORE ke file keystore JSON kamu}"
export FLOP_PW_ENV="${FLOP_PW_ENV:-FLOP_KEY_PASSWORD}"   # nama env var berisi password keystore
export FLOP_PW="$(cat "${FLOP_PW_FILE:?set FLOP_PW_FILE ke file berisi password keystore (mode 600)}")"
export NODE_OPTIONS="--dns-result-order=ipv4first"
export FLOP_INDEXER_URL="https://mailbox.testnet.flop.network"

ROUNDS="${ROUNDS:-12}"        # jumlah ronde
GAP="${GAP:-480}"             # jeda antar ronde (detik)
SPEND_MIN="${SPEND_MIN:-0.5}" # nominal belanja minimum per sesi (FLOP)
LOG="${LOG:-./spend_retry.log}"

log() { echo "$(date -u +%H:%M:%S) $*" | tee -a "$LOG"; }

for round in $(seq 1 "$ROUNDS"); do
  FREE=$(curl -s -m 20 "https://testnet-reader.flop.network/api/accounts/$FLOP_ADDR" \
         | python3 -c "import json,sys;print(int(json.load(sys.stdin)['balance'])/1e18)" 2>/dev/null || echo 0)
  log "round $round: saldo bebas $FREE FLOP"

  if python3 -c "import sys;sys.exit(0 if $FREE>=1.3 else 1)"; then
    export FREE SPEND_MIN
    read -r ESC MINER EP MODEL DUR < <(python3 - <<'PY'
import json, os, urllib.request
FREE = float(os.environ.get("FREE", "0")); MIN = float(os.environ.get("SPEND_MIN", "0.5"))
def get(u): return json.load(urllib.request.urlopen(urllib.request.Request(u, headers={'user-agent':'flop-agent/1.0'}), timeout=25))
# endpoint miner (flopmesh) x offer hidup (mailbox) — cocokkan lewat alamat miner
mesh = {r['miner']: r for r in get("https://flopmesh.com/api/miners")['data']
        if r.get('ready') and r.get('endpoint')}
best = None
for off in (0, 100, 200, 300, 400):
    d = get(f"https://mailbox.testnet.flop.network/api/session-offers?minExpiry=1&limit=100&offset={off}")
    for x in d.get('data', []):
        o = x['offer']
        if o['miner'] not in mesh:
            continue
        esc = int(o['minEscrow']) / 1e18
        dur = int(o.get('maxDuration') or 0)
        if esc > FREE - 0.3 or dur < 600:      # sisakan fee; butuh durasi cukup
            continue
        if best is None or esc < best[0]:
            best = (max(esc, MIN), o['miner'], mesh[o['miner']]['endpoint'],
                    mesh[o['miner']]['model'], dur)
if best:                                        # format desimal biasa (notasi ilmiah ditolak CLI)
    print(f"{best[0]:.18f}".rstrip('0').rstrip('.') or "0", *best[1:])
PY
)
    if [ -n "${MINER:-}" ]; then
      log "coba: miner=$MINER model=$MODEL escrow=$ESC dur=$DUR ep=$EP"
      OUT=$(timeout 200 npx flop --network testnet --rpc wss://testnet.flop.network --rpc-timeout 90000 \
            --keystore "$FLOP_KEYSTORE" --password-env "$FLOP_PW_ENV" \
            session run --miner "$MINER" --endpoint "$EP" --model "$MODEL" \
            --indexer https://mailbox.testnet.flop.network --via offer \
            --max-flop "$ESC" --max-duration "$DUR" --max-tokens 512 \
            --prompt "In about 300 words, explain how payment channels settle off-chain inference work on a blockchain." \
            --output agent 2>&1)
      log "hasil: $(echo "$OUT" | tail -c 300)"
      if echo "$OUT" | grep -q '"ok": true'; then
        sleep 40
        SUM=$(curl -s -m 25 "https://testnet.flopscan.io/api/compute-channels?agent=$FLOP_ADDR" | python3 -c "
import json,sys
d=json.load(sys.stdin).get('data',[])
p=[c for c in d if c.get('paymentStatus')=='PAID']
print(f'settled={len(p)}/{len(d)} channel' + ('; terakhir: '+p[-1]['channelId'][:18] if p else ''))" 2>/dev/null)
        echo "✅ FLOP SETTLED — $SUM"
        log "SUKSES: $SUM"
        exit 0
      fi
    else
      log "tidak ada kandidat offer yang cocok saat ini"
    fi
  else
    log "saldo bebas belum cukup (eskrow channel yang belum settle akan kembali lewat timeout)"
  fi
  sleep "$GAP"
done
echo "⏳ Belum ada inference yang settle. Channel terbuka akan timeout sendiri (~20 menit) dan escrow kembali; jalankan lagi nanti."
