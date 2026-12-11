# GPT-J-6B online serving with MLCommons Endpoints (single GPU)

*Status 2026-10-23. Node names, paths and IPs are from a private lab network and are kept for reproducibility.*

## Summary

We serve GPT-J-6B (FP16) with vLLM on one AMD RX 7600 XT of lab node `dfw0000003` ("node 3") and measure it with the MLCommons Endpoints client, the way a product is measured: requests arrive over HTTP, a few at a time, and we record how long each takes.

This is the online counterpart of an offline GPT-J setup (kept in a separate `inference/gptj-loadgen/` project, not part of this repo) that runs the same model offline under MLPerf LoadGen. The two are not directly comparable: different harness and load pattern, and here prompts are about 11 tokens with outputs capped at 16.

**Status:** a working, verified baseline at concurrency 1 and concurrency 2. Preliminary and **not MLPerf-certified**. It is not yet an Endpoints-style sweep (see "Going further").

*Terms: endpoint = the API address the model answers on; concurrency = requests in flight at once; QPS = requests completed per second; latency = time for one request.*

## Results

The c=1 and c=2 runs are 100 requests each over the same 100 prompts, with 16-token outputs and streaming off. All 220 requests across the four runs succeeded.

| | c=1 | c=2 |
| --- | --- | --- |
| Duration | 73.29 s | 41.31 s |
| Throughput (QPS) | 1.36 | 2.42 |
| Tokens per second | 21.74 | 38.40 |
| Interactivity (tokens/s per request) | n/a | 19.30 |
| Median latency | 732.58 ms | 817.67 ms |
| p99 latency | n/a | 858.66 ms |
| Std deviation | 0.77 ms | 48.47 ms |

Numbers come from `results/gptj-c1-100/report.txt` and `results/gptj-c2-100/report.txt`. I also ran a 10-request smoke test (1.35 QPS) and a 10-request dataset-path check (1.36 QPS).

**What the numbers say**

- Doubling concurrency gave about 1.78x the throughput for about 12% more median latency.
- Likely reason: decoding on one GPU is limited by reading the 12 GB of weights from memory for every token, and two requests can share each read. 12.1 GB at about 288 GB/s is about 42 ms per token, close to the observed 43 to 44 ms; GPU memory activity was 93 to 97% under load. This is consistent with the explanation, not proof.
- The "GFX activity" metric reads 100% on every GPU even when idle, so it cannot show saturation. Memory activity was the usable signal.

## Screenshots

| | |
| --- | --- |
| ![Server running](screenshots/01-server-running.png) | ![Endpoint answering](screenshots/02-endpoint-answers.png) |
| ![GPU loaded](screenshots/03-gpu-loaded.png) | ![c=1 results](screenshots/04-results-c1.png) |
| ![c=2 results](screenshots/05-results-c2.png) | |

## Status

- **Done:** deployed and verified the server; connected the client; ran c=1, c=2 and smoke runs; saved datasets, scripts, reports and evidence with checksums; checked reachability from other nodes; set a restart policy after finding the nightly reboot.
- **Remaining:** confirm the restart policy works (after the 2026-10-24 02:00 UTC reboot); test a real request from another node; anything beyond the current runs (see "Going further").

## Setup on node 3

Everyone shares one account (`onnode`), so all files below are visible to the whole team. Other nodes do not have this setup.

| What | Details |
| --- | --- |
| Server | Container `gptj-api`, image `mlperf-gptj:val`, vLLM 0.19.0, FP16, one GPU, max length 512, port 8000. Restart policy `unless-stopped` (set 2026-10-23, untested until the next reboot). |
| Endpoint | `http://localhost:8000` on node 3; `http://192.168.1.72:8000` from other lab nodes. `/v1/models` answered from `dfw0000002`, `004`, `008` and `009`; no completion request has been sent from another node. Routes: `/v1/models`, `/v1/completions`, `/health`. |
| GPU | Model on `amd-smi` GPU 3 (about 13.2 to 13.4 of 16 GB); the container calls it GPU 0. The other four GPUs were idle. The container needs `HSA_OVERRIDE_GFX_VERSION=11.0.1` (set); the node shell sets 11.0.0, so `rocminfo` shows gfx1100 instead of the real gfx1102. |
| Software | Kernel 5.15.0-194-generic (pinned in GRUB; -198 has no ROCm driver build), AMDGPU DKMS 6.16.13, ROCm 6.4.3. |
| Model, client | `/home/onnode/mlperf-gptj/gptj-fp16-st` (11.1 GB). Client: `/home/onnode/endpoints` (Endpoints 0.1.0, `uv run inference-endpoint`, own `.venv`). |
| Datasets, reports, evidence | `/home/onnode/mlperf-gptj/datasets` · `/home/onnode/endpoints/reports/` · `/home/onnode/mlperf-gptj/evidence/` (Oct 20: 34 files with `MANIFEST.sha256`) · `/home/onnode/handoff-scripts/` |
| Other | `/home/onnode/venvs/rocm-test` (15 GB, PyTorch 2.9.1 for ROCm 6.4, not used by the server or client); `/home/onnode/vllm` (purpose not documented). Disk: 25 GB free of 376 GB. |

**Shared-account rules:** do not stop `gptj-api` or start another GPU job while a benchmark runs; give every run a new `--report-dir`; leave existing reports and evidence folders as they are.

### Node 3 reboots every night

A root cron job on node 3 runs `/sbin/shutdown -r now` at 02:00 UTC daily (seen in the journal and in `last -x` for Oct 20 to 23). Docker stops the container cleanly, and until the restart policy was set it stayed down until started by hand. Another root job (`/usr/local/bin/icp`) runs in the same minute. Whether the reboot is intentional is not known; it is system-wide and not ours to change. So: check the endpoint (and `ls /dev/kfd`) before every run, and never leave a run across 02:00 UTC.

## Run it

```bash
cd /home/onnode/endpoints
ulimit -Sn 65536   # same shell as the run, or it fails with "Too many open files"

uv run inference-endpoint benchmark online \
  --model "/w/gptj-fp16-st" \
  --tokenizer "/home/onnode/mlperf-gptj/gptj-fp16-st" \
  --endpoints http://localhost:8000 \
  --api-type openai_completions \
  --dataset "perf:/home/onnode/mlperf-gptj/datasets/gptj-100.jsonl,format=.jsonl,samples=100" \
  --num-samples 100 --max-output-tokens 16 --streaming off \
  --load-pattern concurrency --target-concurrency 1 \
  --num-workers 4 --warmup --warmup-requests 5 --warmup-drain \
  --report-dir ./reports/<new-run-name>
```

Change `--target-concurrency` for c=2.

- Spell `openai_completions` and `--num-workers` exactly as shown (the tool's quick reference says `--workers`, which did not work on this install; check `--help`).
- Prompts must be pre-tokenized with the GPT-J tokenizer, as the provided datasets are; otherwise the tool falls back to another model's tokenizer.
- A `tokenizer.chat_template is not set` error in the log is harmless.
- Change one setting at a time to compare runs fairly.

## Files in this folder

Copies from node 3, unedited.

- `results/` — raw output of the four online runs (`gptj-smoke`, `gptj-c1-100`, `gptj-c2-100`, `path-check`).
- `evidence/` — proof the server used the GPU and was stable: `amd-smi` captures, container log, GPU sample under load, `RUN-SUMMARY.txt`.
- `datasets/` — `gptj-smoke.jsonl` (10 prompts), `gptj-100.jsonl` (100 prompts), `SHA256SUMS`, and `tokenize_dataset.py` (a reconstruction of the lost script that built them).
- `WORK-LOG.md` — chronological log: what was done, what broke, where the proof is.
- `scripts/` — read-only or copy-only helper scripts used on node 3.

Not included (stay on node 3): model weights, the Docker image (31.3 GB), the benchmark tool.

## Limits

- Preliminary: single runs, the longest about 73 seconds, 100 short prompts, 16-token outputs. Not validated, not MLPerf-certified (this is the Endpoints client, not LoadGen).
- The server's memory holds about four full-length (512-token) requests at once, so longer prompts and higher concurrency will reach that limit sooner.
- Multi-GPU serving through this endpoint is not validated (offline multi-GPU results exist in the separate `gptj-loadgen` project).
- `dfw0000002` cannot host the client: no `uv`, and its disk is full. Nodes 4, 8 and 9 have no Docker.
- Not checked: whether anything else (such as an `etc-miner` container) used the GPU during the runs. Memory was idle on the model's GPU before the runs, which suggests not.
- The client warns that warmup ran without `--warmup-salt`; the server's prefix-cache hit rate was 0.0%.

## Going further

Not required unless the project asks for it. An official-style Endpoints result (per the MLCommons Endpoints page and the tool's docs; the rules themselves need a sign-up and have not been read) is a curve of 7 to 32 points, each run at least 600 seconds, with accuracy validated, reporting concurrency, interactivity, system tokens per second and TTFT P90.

- **To get there:** a concurrency sweep with larger `--num-samples` (600 seconds is about 816 requests at c=1 and 1,500 at c=2, at these rates; whether prompts repeat beyond 100 is untested), streaming on for TTFT (probably required; unconfirmed), longer outputs, and a real dataset with accuracy scoring.
- **Tool support:** `--runtime.min-issue-duration-ms` sizes Poisson runs; there is a submission flow (`inference-endpoint init submission`, then `benchmark from-config`). The example ruleset is `mlperf-inference-v5.1`; whether it supports GPT-J is unknown, and GPT-J has no example in the tool.
- **Other models:** the tool's examples cover Llama, GPT-OSS 120B and DeepSeek R1. Llama 3.1 8B in FP16 (about 16 GB of weights) will not fit one 16 GB GPU.
