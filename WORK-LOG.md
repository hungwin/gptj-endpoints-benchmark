# Work log: GPT-J-6B online serving (Brian, serving side)

*Updated 2026-10-23 · Node `dfw0000003` ("node 3")*

What I did, in order, what went wrong, and where the proof is. Results, setup and how to run are in `README.md`.

## Goal

Serve GPT-J-6B behind an API on one GPU and connect the MLCommons Endpoints client, so benchmarking (Ethan) can run on a working, verified server.

## 1. Server (2026-10-20)

- Container `gptj-api` (image `mlperf-gptj:val`, vLLM 0.19.0), GPT-J-6B FP16, one GPU, max length 512, GPU memory 0.80, eager mode, port 8000. First started 19:50 UTC.
- Needs `HSA_OVERRIDE_GFX_VERSION=11.0.1` (native target gfx1102).
- Weights take 11.3 GiB; the KV cache gets 0.94 GiB, enough for about four full-length (512-token) requests at once.

## 2. Connecting the client

Three blockers, fixed without changing the `~/endpoints` repository:

| Problem | Fix |
| --- | --- |
| "Too many open files" (ZMQ) | `ulimit -Sn 65536` in the same shell as the run |
| Client defaulted to another model's tokenizer | Pre-tokenized the prompts with the local GPT-J tokenizer |
| Option names failed | `--api-type openai_completions` and `--num-workers 4` |

A `tokenizer.chat_template is not set` error in the log is harmless.

## 3. Runs

| Run | Requests | Concurrency | Result |
| --- | --- | --- | --- |
| `gptj-smoke` | 10 | 1 | 1.35 QPS, 21.54 tokens/s |
| `gptj-c1-100` | 100 | 1 | 1.36 QPS, 21.74 tokens/s, median 732.58 ms |
| `gptj-c2-100` | 100 | 2 | 2.42 QPS, 38.40 tokens/s, median 817.67 ms |
| `path-check` | 10 | 1 | 1.36 QPS, 21.56 tokens/s (rerun from the preserved dataset path) |

220 requests, no failures; preliminary, not MLPerf-certified. Ethan's reruns and offline run (Oct 22) are in the README results table.

## 4. Verification

- **On the right GPU:** `amd-smi` showed 13,380 MB used on GPU 3 and about 26 MB on the other four.
- **Doing real work:** GPU memory activity was 93 to 97% during generation and 0% idle. The "GFX activity" metric read 100% even when idle, so I did not use it.
- **Stable during the runs:** 0 restarts and no out-of-memory kill at the Oct 20 check. The kernel was -194 for all Oct 20 runs (`last -x`).
- A loop of 15 requests all returned HTTP 200, but the codes were only printed to the terminal, not saved.

## 5. Saving the work

- Copied the test datasets from `/tmp` into `~/mlperf-gptj/datasets` with checksums.
- The original tokenizing script was lost; I wrote `tokenize_dataset.py` to rebuild it. It reproduced the existing dataset in 100 of 100 cases (the file differed only in key order).
- Bundled the evidence (34 files plus a checksum manifest) in `~/mlperf-gptj/evidence/2026-10-20/`, and staged a 45-file push folder.

## 6. Other nodes (2026-10-20)

| Node | Findings |
| --- | --- |
| `dfw0000002` | ResNet/LoadGen images, no LLM, no `uv`, disk 100% full |
| `dfw0000004`, `008`, `009` | No models, no Docker. Node 9 has 55 GB free but Python 3.10 and no `uv` |
| All four | `http://192.168.1.72:8000/v1/models` answered with the GPT-J model list |

Only `/v1/models` was tested from other nodes, not a real completion request.

## 7. Incident: nightly reboot (2026-10-21 to 23)

| When (UTC) | What |
| --- | --- |
| Oct 21 02:01 | Node rebooted into kernel -198, which has no ROCm driver build, so `/dev/kfd` disappeared and the container could not restart (Ethan's account, not checked by me) |
| Oct 21 22:45 | Ethan pinned GRUB to kernel 5.15.0-194-generic and rebooted; the GPU came back |
| Oct 22 02:00 | Another reboot; the container stopped cleanly (exit 0) and stayed down about 13.5 hours until it was started again at 15:36 |
| Oct 23 02:00 | Another reboot; the endpoint was down until I started the container at 16:06 (`docker start`; `/v1/models` answered and GPU 3 showed 13,166 MB) |

Cause: the journal shows a root cron job running `/sbin/shutdown -r now` at 02:00 UTC every day. It is not apt's unattended-upgrades (automatic reboot is not enabled) and not a systemd timer or my user's crontab. A second root job, `/usr/local/bin/icp`, runs in the same minute; its purpose is unknown. Who set these up, and whether the reboot is intentional, is not known; I did not touch them.

Fix on our side: I set restart policy `unless-stopped` on `gptj-api` (`docker update`; confirmed with `docker inspect`). It is untested until the 2026-10-24 02:00 UTC reboot.

## Corrections made along the way

- The GPU target is gfx1102. The node shell's `HSA_OVERRIDE_GFX_VERSION=11.0.0` is why `rocminfo` shows gfx1100.
- The model is on `amd-smi` GPU 3, which the container calls GPU 0.
- Early latency figures were replaced with the values from each run's `report.txt`.
- My guess that automatic updates were rebooting the node was wrong; the cause is the cron job above.

## Open

- Whether more benchmarking (concurrency above 2, streaming, longer prompts and outputs, a full sweep) or another model is in scope: waiting on the PM. See "Going further" in the README.
- Ethan's c=1 column source, the exact offline command and his report folder names; his raw reports are in `~/mlperf-gptj/evidence/2026-10-22.tar.gz` on node 3, not yet in the repo folder.
- A real completion request from another node: not tested.
- Whether a miner process ran on node 3 during the runs: not checked.
- Node 3 disk is 94% used; the 15 GB `rocm-test` environment is the largest item I found.
- The work split with Ethan is my understanding, not confirmed.

## Where the proof is

| Claim | File |
| --- | --- |
| Run numbers | `results/<run>/report.txt`; `evidence/RUN-SUMMARY.txt` |
| Model on GPU 3, others idle | `evidence/` (`amd-smi` captures) |
| GPU activity under load | `evidence/gpu3-sample.txt` |
| Server config and logs | `evidence/vllm-container.log` |
| Datasets unchanged | `datasets/SHA256SUMS` |
