#!/usr/bin/env bash
set -u
OUT="${1:-$HOME/serving-evidence-$(date +%Y%m%d-%H%M%S).txt}"
RUN_DIR="${RUN_DIR:-$HOME/endpoints/reports/gptj-c2-100}"
ROCMINFO="$(command -v rocminfo || echo /opt/rocm-6.4.3/bin/rocminfo)"

{
  echo "== time / host =="; date -Is; hostname; hostname -I
  echo; echo "== container =="
  docker inspect gptj-api --format 'status={{.State.Status}} restarts={{.RestartCount}} oomkilled={{.State.OOMKilled}} restartpolicy={{.HostConfig.RestartPolicy.Name}} started={{.State.StartedAt}}'
  echo; echo "== /v1/models =="
  curl -sS --max-time 10 http://localhost:8000/v1/models; echo
  echo; echo "== vLLM log, key lines =="
  docker logs gptj-api 2>&1 | grep -n -i -E 'platform|rocm|loading took|model weights|kv cache|maximum concurrency|gpu memory|oom|error' | head -40
  echo; echo "== VRAM used per GPU (amd-smi index) =="
  amd-smi metric --mem-usage | grep -E '^GPU|USED_VRAM'
  echo; echo "== GFX / UMC activity per GPU (amd-smi index) =="
  amd-smi metric --usage | grep -E '^GPU|GFX_ACTIVITY|UMC_ACTIVITY'
  echo; echo "== GPU architecture strings (rocminfo) =="
  if [ -x "$ROCMINFO" ]; then
    "$ROCMINFO" 2>/dev/null | grep -i -E 'Marketing Name|gfx' | sort | uniq -c
  else
    echo "rocminfo not found at $ROCMINFO"
  fi
  echo; echo "== disk =="; df -h /
  echo; echo "== benchmark report: $RUN_DIR =="
  if [ -f "$RUN_DIR/report.txt" ]; then
    grep -E 'Total samples issued|Total samples succeeded|Total samples failed|Total samples dropped|Duration:|QPS:|TPS:|E2E average interactivity|OSL per-turn mean' "$RUN_DIR/report.txt"
    echo
    grep -n -A 6 -E '^Latency:|^Input sequence lengths:|^Output sequence lengths:' "$RUN_DIR/report.txt"
  else
    echo "no report.txt in $RUN_DIR"
  fi
} 2>&1 | tee "$OUT"

echo; echo "Saved to $OUT"
