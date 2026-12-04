#!/usr/bin/env bash
# Retry klaim faucet FLOP testnet sampai berhasil. Diam kalau belum; lapor HANYA saat sukses.
#
# Kenapa perlu loop: saat rame, faucet membalas HTTP 503 `faucet_busy`
# ("The claim queue is full. This attempt did not reach the faucet.") + `retry_after_seconds`.
# Percobaan yang ditolak TIDAK memakai kuota. Jangan spam: ikuti retry_after dari faucet.
#
# Konfigurasi (isi dulu):
export FLOP_ADDR="${FLOP_ADDR:?set FLOP_ADDR ke alamat wallet kamu (SS58)}"
export FLOP_KEYSTORE="${FLOP_KEYSTORE:?set FLOP_KEYSTORE ke file keystore JSON kamu}"
export FLOP_PW="${FLOP_PW:?set FLOP_PW ke password keystore}"
export FLOP_PW_ENV="${FLOP_PW_ENV:-FLOP_PW}"
export NODE_OPTIONS="--dns-result-order=ipv4first"

ROUNDS="${ROUNDS:-40}"
LOG="${LOG:-./faucet_retry.log}"
FLOP="npx flop --network testnet --rpc wss://testnet.flop.network --rpc-timeout 90000 --keystore $FLOP_KEYSTORE --password-env $FLOP_PW_ENV"

log() { echo "$(date -u +%H:%M:%S) $*" | tee -a "$LOG"; }

for i in $(seq 1 "$ROUNDS"); do
  OUT=$(timeout 150 $FLOP faucet request --json 2>&1 | tail -c 2000)
  echo "$OUT" > /tmp/flop_faucet_out.json
  PARSED=$(python3 - <<'PY'
import json
try:
    d = json.load(open('/tmp/flop_faucet_out.json'))
except Exception:
    d = {}
print(d.get('ok'), d.get('reason') or d.get('status') or '', d.get('retry_after_seconds') or 0)
PY
)
  OK=$(echo "$PARSED" | awk '{print $1}')
  REASON=$(echo "$PARSED" | awk '{print $2}')
  WAIT=$(echo "$PARSED" | awk '{print $3}')

  if [ "$OK" = "True" ]; then
    BAL=$(curl -s -m 20 "https://testnet-reader.flop.network/api/accounts/$FLOP_ADDR" \
          | python3 -c "import json,sys;print(int(json.load(sys.stdin)['balance'])/1e18)" 2>/dev/null)
    echo "✅ FAUCET FLOP BERHASIL — saldo wallet sekarang $BAL FLOP"
    log "SUKSES"
    exit 0
  fi
  log "percobaan $i: $REASON (wait ${WAIT}s)"
  case "$REASON" in
    agent_daily_cap|daily_cap|cooldown)
      echo "⏸️ Faucet: kena batas harian ($REASON). Coba lagi nanti; nggak ada yang hilang."; exit 0;;
    agent_spend_missing)
      echo "ℹ️ Grant sebelumnya harus dibelanjakan dulu (min ~0,5 FLOP) sebelum refill 10 FLOP."; exit 0;;
  esac
  W=${WAIT:-45}; [ "$W" -lt 30 ] && W=30; sleep "$W"
done
log "selesai tanpa klaim"
