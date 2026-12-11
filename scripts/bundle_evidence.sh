#!/usr/bin/env bash
set -u
DEST="${1:-$HOME/mlperf-gptj/evidence/$(date +%F)}"
mkdir -p "$DEST/benchmark-runs" "$DEST/serving" "$DEST/gpu"

echo "== run folder sizes =="
du -sh "$HOME"/endpoints/reports/gptj-smoke "$HOME"/endpoints/reports/gptj-c1-100 "$HOME"/endpoints/reports/gptj-c2-100 2>&1

echo
echo "== benchmark runs (copy, no overwrite) =="
for r in gptj-smoke gptj-c1-100 gptj-c2-100; do
  src="$HOME/endpoints/reports/$r"
  if [ -d "$src" ]; then cp -rn "$src" "$DEST/benchmark-runs/" && echo "ok: $r"; else echo "MISSING: $src"; fi
done

echo
echo "== files saved by earlier checks =="
for f in /tmp/gpu3-sample.txt "$HOME"/serving-evidence-*.txt "$HOME"/preserve-output.txt "$HOME"/mlperf-gptj/datasets/SHA256SUMS; do
  if [ -f "$f" ]; then cp -n "$f" "$DEST/serving/" && echo "ok: $f"; else echo "MISSING: $f"; fi
done

echo
echo "== fresh captures =="
docker logs gptj-api > "$DEST/serving/vllm-container.log" 2>&1 && echo "ok: vllm-container.log"
docker inspect gptj-api > "$DEST/serving/container-inspect.json" 2>&1 && echo "ok: container-inspect.json"
{ date -Is; hostname; hostname -I; env | grep -i HSA; } > "$DEST/gpu/host-env.txt" 2>&1
amd-smi static --asic > "$DEST/gpu/amd-smi-static-asic.txt" 2>&1 && echo "ok: amd-smi static"
amd-smi metric --mem-usage > "$DEST/gpu/amd-smi-mem-usage.txt" 2>&1 && echo "ok: amd-smi mem-usage"
amd-smi metric --usage > "$DEST/gpu/amd-smi-usage-idle.txt" 2>&1 && echo "ok: amd-smi usage"

echo
echo "== run summary pulled from the report.txt files =="
{
  for r in gptj-smoke gptj-c1-100 gptj-c2-100; do
    rep="$DEST/benchmark-runs/$r/report.txt"
    echo "=== $r ==="
    if [ -f "$rep" ]; then
      grep -E 'Total samples (issued|succeeded|failed|dropped)|Duration:|QPS:|TPS:|E2E average interactivity|OSL per-turn mean' "$rep"
      grep -A 6 -E '^Latency:' "$rep"
      grep -A 6 -E '^Output sequence lengths:' "$rep"
    else
      echo "no report.txt"
    fi
    echo
  done
} > "$DEST/RUN-SUMMARY.txt"
cat "$DEST/RUN-SUMMARY.txt"

echo "== manifest and tarball =="
( cd "$DEST" && find . -type f ! -name MANIFEST.sha256 -print0 | sort -z | xargs -0 sha256sum > MANIFEST.sha256 )
tar -czf "$DEST.tar.gz" -C "$(dirname "$DEST")" "$(basename "$DEST")"
echo "files:"; find "$DEST" -type f | wc -l
du -sh "$DEST" "$DEST.tar.gz"
echo
echo "Folder:  $DEST"
echo "Tarball: $DEST.tar.gz"
