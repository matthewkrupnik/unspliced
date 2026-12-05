# OpenRouter ad detection bench

Compares ad detection models through OpenRouter only. One reference model
(Claude Opus 5.5 at high effort) labels every episode, and each candidate is
scored against those labels. The two synthetic fixtures in
`../eval/fixtures/` also have human ground truth, so every model, including
the reference, is checked against that as well.

Stdlib Python, no Rust bridge. The prompt, response schema and limits come
from the signed policy bundle
(`ModelGatewayWorker/manifests/analysis-policy/v4.json`). The Worker's v3
path is ported in `bench.py` from `src/promo_v3.rs`, `v3_windowing.rs` and
`v3_analysis.rs`:

- 800-segment windows with 120 overlap, at most 4 in flight.
- Sorted-key input JSON with no times.
- Receipt and evidence validation.
- One repair turn, with the same feedback text and the same rule that a
  repair must not drop breaks.
- Whole-episode validation (coverage, 600-second breaks, ad budget).
- Tiered merging.

## Usage

```
python3 bench.py fetch                      # transcripts listed in corpus/sources.json -> corpus/real/
python3 bench.py run --key-file <openrouter key file> --max-spend 15 [--models reference,glm-5.3-flash] [--episodes ...] [--repeats N]
python3 bench.py report                     # writes runs/report.md
python3 -m unittest test_bench              # offline tests
```

- **Saved results.** `run` skips any episode that already has a result in
  `runs/<model>/`. Pass `--force` to run it again.
- **Spend cap.** Each call reserves its worst case against `--max-spend`
  before it is sent. It then settles at the cost OpenRouter reports
  (`usage.cost`). Spend adds up across runs in `runs/ledger.json`.

## Models (`models.json`)

- **Host pinning.** Each model is pinned to its maker's own host:
  `provider.only`, no fallbacks, and `max_price` set to the standard price.
  The cheaper flex tiers are ignored so latency matches production.
- **Why pin.** OpenRouter's catalogue price is the cheapest host, which is
  often a 4-bit quantization. That can be a different model at a different
  price.
- **Privacy.** `data_collection: deny` is set on every call.
- **DeepSeek host.** DeepSeek's own host may train on prompts, so `data_collection: deny`
  excludes it; DeepSeek V4.1 Flash runs on DeepInfra's fp8 endpoint instead.
- **Output format.** Hosts without structured outputs (MiniMax) get
  `json_object` and are validator-only. A single surrounding code fence
  is stripped and counted.

## Corpus

- **Synthetic.** The two fixtures, which have ground truth.
- **Real.** Ten publisher transcripts from `<podcast:transcript>` feed tags
  (`corpus/sources.json` says why each was picked). The VTT cues become the
  segments. The text is third-party, so it is fetched, not committed.
- **Missing inserted ads.** Networks that insert ads per listener (Omny for
  iHeart and Pushkin) publish transcripts of the clean file. Those episodes
  test lead-ins ("after the break"), promos, paid-feed pitches and
  editorial negatives, not the inserted ads themselves.

## Scoring

- **Auto-skip spans.** These are validated spans with confidence ≥ 0.8,
  which is what the app skips.
- **Seconds.** For each candidate against the reference: seconds missed and
  extra seconds skipped.
- **Breaks.** A reference break counts as caught when at least half of it is
  covered.
- **Failed runs.** A failed analysis (validation still failing after the
  repair, or an HTTP failure) skips nothing, so all of that episode's ads
  count as missed.
- **Speed.** Wall time per episode, and calls over production's 120-second
  per-call limit, are reported. They are not enforced.

Agreement with Opus is not accuracy. Opus can be wrong, so check the
synthetic ground-truth column and read the disagreements before trusting a
ranking.
