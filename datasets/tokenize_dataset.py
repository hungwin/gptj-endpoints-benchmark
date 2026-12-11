#!/usr/bin/env python3
"""Reconstruction of the pre-tokenization step (not the original script)."""
import argparse, json, os, sys

PROMPT_CANDIDATES = ["text_input", "prompt", "input", "text", "question"]
REF_CANDIDATES = ["ref_output", "output", "response", "answer", "target"]

def pick(record, candidates, override):
    if override:
        return override if override in record else None
    for name in candidates:
        if name in record:
            return name
    return None

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--src", required=True)
    ap.add_argument("--dst", required=True)
    ap.add_argument("--n", type=int, default=100)
    ap.add_argument("--tokenizer-dir", default=os.path.expanduser("~/mlperf-gptj/gptj-fp16-st"))
    ap.add_argument("--prompt-field", default=None)
    ap.add_argument("--ref-field", default=None)
    ap.add_argument("--compare", default=None)
    args = ap.parse_args()

    dst = os.path.expanduser(args.dst)
    if os.path.exists(dst):
        sys.exit(f"refusing to overwrite existing file: {dst}")

    from transformers import AutoTokenizer
    tok = AutoTokenizer.from_pretrained(os.path.expanduser(args.tokenizer_dir), local_files_only=True)

    records = []
    with open(os.path.expanduser(args.src)) as f:
        for line in f:
            line = line.strip()
            if line:
                records.append(json.loads(line))
            if len(records) >= args.n:
                break
    if not records:
        sys.exit("no records read from --src")

    print("fields in first source record:", sorted(records[0].keys()))
    pf = pick(records[0], PROMPT_CANDIDATES, args.prompt_field)
    rf = pick(records[0], REF_CANDIDATES, args.ref_field)
    if pf is None:
        sys.exit("could not find a prompt field; pass --prompt-field NAME")
    print(f"prompt field: {pf} | reference field: {rf}")

    out = []
    for r in records:
        text = r[pf]
        if not isinstance(text, str):
            sys.exit(f"prompt field {pf!r} is not a string: {type(text).__name__}")
        ref = r.get(rf, "") if rf else ""
        rec = dict(r)
        rec["input_tokens"] = tok(text)["input_ids"]
        rec["text_input"] = text
        rec["ref_output"] = ref if isinstance(ref, str) else json.dumps(ref)
        out.append(rec)

    os.makedirs(os.path.dirname(dst) or ".", exist_ok=True)
    with open(dst, "w") as f:
        for rec in out:
            f.write(json.dumps(rec) + "\n")

    lens = [len(r["input_tokens"]) for r in out]
    print(f"wrote {len(out)} records to {dst}")
    print(f"input length: min {min(lens)}, max {max(lens)}, mean {sum(lens)/len(lens):.2f}"
          "  (existing 100-prompt set: min 9, max 14, mean 10.90)")

    if args.compare:
        with open(os.path.expanduser(args.compare)) as f:
            ref = [json.loads(l) for l in f if l.strip()]
        n = min(len(ref), len(out))
        same_tokens = sum(1 for a, b in zip(out[:n], ref[:n]) if a["input_tokens"] == b.get("input_tokens"))
        same_text = sum(1 for a, b in zip(out[:n], ref[:n]) if a["text_input"] == b.get("text_input"))
        print(f"compare vs {args.compare}: {n} records")
        print(f"  identical text_input:   {same_text}/{n}")
        print(f"  identical input_tokens: {same_tokens}/{n}")
        if same_tokens != n:
            print("  NOT identical: do not replace the existing dataset with this output.")

if __name__ == "__main__":
    main()
