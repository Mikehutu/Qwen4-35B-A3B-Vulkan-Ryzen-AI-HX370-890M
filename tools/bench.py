#!/usr/bin/env python3
"""Reproducible 3-rep median benchmark for Qwen4-35B-A3B llama-server endpoint.

Uses only Python stdlib. Runs 1 warmup request followed by N timed requests
with cache_prompt=false and unique prefix salt per rep to measure true uncached
prefill (pp) and decode (tg) tok/s medians plus MTP draft acceptance rate.
"""

import argparse
import json
import statistics
import sys
import urllib.request

PROMPT_BODY = (
    "In modern unified-memory heterogeneous computing architectures such as AMD Ryzen AI 300 "
    "(Strix Point with Radeon 890M RDNA 3.5 iGPU and XDNA 2 AIE2P NPU sharing a 128-bit DDR5-5600 "
    "memory bus at 89.6 GB/s), sparse Mixture-of-Experts language models activate only a small "
    "fraction of parameters per token while keeping huge knowledge tables such as per-layer n-gram "
    "engram embeddings resident in host DDR5 RAM. "
) * 8


def post_completion(base_url: str, prompt: str, n_predict: int) -> dict:
    payload = json.dumps({
        "prompt": prompt,
        "n_predict": n_predict,
        "temperature": 0.0,
        "cache_prompt": False,
    }).encode("utf-8")
    req = urllib.request.Request(
        f"{base_url.rstrip('/')}/completion",
        data=payload,
        headers={"Content-Type": "application/json"},
    )
    with urllib.request.urlopen(req, timeout=300) as resp:
        return json.loads(resp.read().decode("utf-8"))


def main() -> int:
    ap = argparse.ArgumentParser(description="Benchmark Qwen4-35B-A3B llama-server (3-rep medians).")
    ap.add_argument("--url", default="http://127.0.0.1:18083", help="llama-server base URL")
    ap.add_argument("--reps", type=int, default=3, help="Number of timed repetitions")
    ap.add_argument("--tokens", type=int, default=128, help="Tokens to generate per repetition")
    args = ap.parse_args()

    print(f"Target: {args.url} | reps={args.reps} | n_predict={args.tokens}", flush=True)
    print("Warmup...", flush=True)
    _ = post_completion(args.url, "Warmup: reply OK.", 16)

    pp_vals, tg_vals, acc_vals = [], [], []
    for rep in range(1, args.reps + 1):
        prompt = (
            f"[Run {rep} seed={1000 + rep * 37}] {PROMPT_BODY}\n"
            "Summarize the key hardware bottleneck in three bullet points:\n"
        )
        res = post_completion(args.url, prompt, args.tokens)
        tm = res.get("timings", {})
        pp = float(tm.get("prompt_per_second", 0.0))
        tg = float(tm.get("predicted_per_second", 0.0))
        pn = int(tm.get("prompt_n", 0))
        gn = int(tm.get("predicted_n", 0))
        dn = int(tm.get("draft_n", 0))
        da = int(tm.get("draft_n_accepted", 0))

        pp_vals.append(pp)
        tg_vals.append(tg)
        extra = ""
        if dn > 0:
            acc = da / dn
            acc_vals.append(acc)
            extra = f" | mtp_accept={da}/{dn} ({100.0 * acc:.1f}%)"
        print(f"  Rep {rep}: pp({pn})={pp:.2f} tok/s | tg({gn})={tg:.2f} tok/s{extra}", flush=True)

    med_pp = statistics.median(pp_vals)
    med_tg = statistics.median(tg_vals)
    summary = f"\nMEDIAN ({args.reps} reps): prefill={med_pp:.2f} tok/s | decode={med_tg:.2f} tok/s"
    if acc_vals:
        summary += f" | mtp_accept={100.0 * statistics.median(acc_vals):.1f}%"
    print(summary)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
