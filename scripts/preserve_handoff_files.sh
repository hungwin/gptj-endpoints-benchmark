#!/usr/bin/env bash
set -u
DEST="${1:-$HOME/mlperf-gptj/datasets}"
mkdir -p "$DEST"

echo "== copying datasets to $DEST (no overwrite) =="
for f in /tmp/gptj-smoke.jsonl /tmp/gptj-100.jsonl; do
  if [ -f "$f" ]; then
    cp -n "$f" "$DEST/" && echo "ok: $f"
  else
    echo "MISSING: $f"
  fi
done

echo
echo "== sizes and checksums =="
( cd "$DEST" && ls -l gptj-*.jsonl 2>/dev/null && sha256sum gptj-*.jsonl 2>/dev/null | tee SHA256SUMS )
for f in /tmp/gptj-smoke.jsonl /tmp/gptj-100.jsonl; do
  [ -f "$f" ] && [ -f "$DEST/$(basename "$f")" ] && \
    { cmp -s "$f" "$DEST/$(basename "$f")" && echo "identical: $(basename "$f")" || echo "DIFFERS: $(basename "$f") (kept the existing copy in $DEST)"; }
done

echo
echo "== disk (root) =="
df -h /

echo
echo "== looking for the original tokenizer script =="
echo "-- files mentioning local_files_only (excluding environments and caches) --"
grep -rl --include='*.py' --include='*.sh' 'local_files_only' "$HOME" /tmp \
  --exclude-dir=.venv --exclude-dir=venvs --exclude-dir=node_modules --exclude-dir=.cache \
  --exclude-dir=site-packages --exclude-dir=.git 2>/dev/null | head -20
echo "-- shell history lines mentioning the dataset --"
grep -n 'gptj-100.jsonl\|gptj-smoke.jsonl' "$HOME/.bash_history" 2>/dev/null | tail -10
echo
echo "Done. Record the destination ($DEST) and any script found above in the report (issue 5)."
