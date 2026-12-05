"""Offline tests for bench.py (no network): receipts, windows, validation,
repair flow, wire shape and scoring."""

import json
import unittest
from pathlib import Path

import bench

FIXTURES = bench.WORKER / "eval/fixtures"


def request(n=5, length=10.0):
    segs = [{"id": (i + 1) * 10, "start": i * length, "end": (i + 1) * length,
             "text": f"Segment {i} says word{i} and more words here."} for i in range(n)]
    return {"request_id": "r", "episode_id": "e", "podcast_id": "p", "episode_title": "E", "podcast_title": "P",
            "transcript": {"language_code": "en", "audio_duration": n * length, "segment_count": n}, "segments": segs}


def span(a, b, conf=0.9, start="Segment", end="here", evidence=None, kind="host_read_ad"):
    return {"kind": kind, "label": "Ad", "start_segment_id": a, "end_segment_id": b, "confidence": conf,
            "evidence_quote": evidence or "and more words", "start_quote": start, "end_quote": end}


class FakeModel:
    def __init__(self, texts):
        self.texts, self.seen = list(texts), []

    def call(self, messages, ledger):
        self.seen.append(messages)
        return {"text": self.texts.pop(0), "issue": None, "cost": 0.01, "latency_s": 1.0, "attempts": 1}


class ReceiptTests(unittest.TestCase):
    def test_token_contract_matches_rust(self):
        self.assertEqual(bench.tokens("CAFÉ—İ Ⅳ ² don't .org."), ["café", "i̇", "ⅳ", "²", "don", "t", "org"])
        self.assertEqual(bench.tokens("Straße STRASSE σ ς ΟΣ İSTANBUL"),
                         ["straße", "strasse", "σ", "ς", "οσ", "i̇stanbul"])

    def test_receipt_must_be_unique(self):
        self.assertEqual(bench.receipt_position("a b c a b", "c a"), (2, 4, 5))
        self.assertIsNone(bench.receipt_position("a b c a b", "a b"))
        self.assertIsNone(bench.receipt_position("a b", ""))


class WindowTests(unittest.TestCase):
    def test_windows_match_v3_windowing(self):
        self.assertEqual([bench.window_count(n) for n in (1, 800, 801, 1480, 1481, 2452)], [1, 1, 2, 2, 3, 4])
        req = request(1640)
        parts = bench.windows(req)
        self.assertEqual([p["segments"][0]["id"] for p in parts], [10, 6810, 13610])
        self.assertEqual([p["transcript"]["segment_count"] for p in parts], [800, 800, 280])

    def test_model_input_sorted_and_timeless(self):
        text = bench.model_input(request(1))
        self.assertTrue(text.startswith('{"episode":"E","language":"en","podcast":"P","policy":"promo_ad_breaks_v3"'))
        self.assertNotIn("start", text)


class ParseTests(unittest.TestCase):
    def test_strict_shape(self):
        good = json.dumps({"spans": [span(10, 20)]})
        self.assertEqual(bench.parse_output(good)[1], None)
        self.assertEqual(bench.parse_output("```json\n" + good + "\n```")[1], "fence_stripped")
        extra = dict(span(10, 20), note="x")
        self.assertEqual(bench.parse_output(json.dumps({"spans": [extra]})), (None, "v3_malformed_model_json"))
        boolean = dict(span(10, 20), start_segment_id=True)
        self.assertIsNone(bench.parse_output(json.dumps({"spans": [boolean]}))[0])
        self.assertIsNone(bench.parse_output('{"spans": [], "x": 1}')[0])


class ValidationTests(unittest.TestCase):
    def test_valid_span_times_and_merge(self):
        req = request()
        out = bench.validate(req, {"spans": [span(10, 10), span(20, 30)]}, True)
        self.assertEqual(out["issues"], [])
        self.assertEqual([(s["start_time"], s["end_time"]) for s in out["spans"]], [(0.0, 30.0)])

    def test_tiers_do_not_merge(self):
        out = bench.validate(request(), {"spans": [span(10, 10, 0.5), span(20, 20, 0.9)]}, True)
        self.assertEqual(len(out["spans"]), 2)

    def test_receipt_and_evidence_mismatch(self):
        req = request()
        bad = bench.validate(req, {"spans": [span(10, 20, start="nowhere")]}, True)
        self.assertEqual(bad["issues"], ["v3_boundary_receipt_mismatch:10-20"])
        ev = bench.validate(req, {"spans": [span(10, 20, evidence="not in source")]}, True)
        self.assertEqual(ev["issues"], ["v3_evidence_mismatch:10-20"])
        unknown = bench.validate(req, {"spans": [span(10, 99)]}, True)
        self.assertEqual(unknown["issues"], ["v3_unknown_boundary:10-99"])

    def test_mixed_long_boundary_trims_inward(self):
        req = request(5, length=30.0)
        out = bench.validate(req, {"spans": [span(10, 30, start="word0")]}, False)
        self.assertEqual(out["spans"][0]["start_segment_id"], 20)
        self.assertIn("v3_boundary_trimmed:10-30", out["notices"])

    def test_covers_request_and_budget(self):
        req = request(5)
        self.assertIn("v3_covers_request:10-50", bench.validate(req, {"spans": [span(10, 50)]}, True)["issues"])
        self.assertEqual(bench.validate(req, {"spans": [span(10, 50)]}, False)["issues"], [])
        self.assertEqual(bench.ad_budget_seconds({"audio_duration": 3600}), 1440)
        self.assertEqual(bench.ad_budget_seconds({"audio_duration": 60}), 600)

    def test_synthetic_fixture_truth_validates(self):
        manifest = json.loads((FIXTURES / "manifest.json").read_text())
        for fx in manifest["fixtures"]:
            req = json.loads((FIXTURES / fx["request"]).read_text())
            by_id = {s["id"]: s for s in req["segments"]}
            spans = []
            for a, b in fx["ground_truth"]["pods"]:
                first, last = bench.tokens(by_id[a]["text"]), bench.tokens(by_id[b]["text"])
                spans.append(span(a, b, start=" ".join(first[:12]), end=" ".join(last[-12:]),
                                  evidence=" ".join(first[:6])))
            out = bench.validate(req, {"spans": spans}, True)
            self.assertEqual(out["issues"], [], fx["name"])


class RepairTests(unittest.TestCase):
    def test_repair_turn_then_success(self):
        req = request()
        model = FakeModel([json.dumps({"spans": [span(10, 20, start="nowhere")]}),
                           json.dumps({"spans": [span(10, 20)]})])
        out = bench.analyze_window(model, req, True, None)
        self.assertTrue(out["ok"])
        self.assertTrue(out["repaired"])
        roles = [m["role"] for m in model.seen[1]]
        self.assertEqual(roles, ["system", "user", "assistant", "user"])
        self.assertIn("v3_boundary_receipt_mismatch:10-20", model.seen[1][3]["content"])
        self.assertIn('"actual_source_text"', model.seen[1][3]["content"])

    def test_repair_that_drops_a_break_fails(self):
        req = request()
        model = FakeModel([json.dumps({"spans": [span(10, 10), span(30, 40, start="nowhere")]}),
                           json.dumps({"spans": []})])
        out = bench.analyze_window(model, req, True, None)
        self.assertFalse(out["ok"])
        self.assertIn("v3_repair_lost_candidate", out["issues"])

    def test_malformed_twice_fails(self):
        out = bench.analyze_window(FakeModel(["nope", "still nope"]), request(), True, None)
        self.assertFalse(out["ok"])


class WireTests(unittest.TestCase):
    def test_pin_and_formats(self):
        specs = bench.load_models()
        strict = bench.Model(specs["glm-5.3-flash"], "k").wire([])
        self.assertEqual(strict["response_format"]["type"], "json_schema")
        self.assertEqual(strict["provider"]["only"], ["z-ai"])
        self.assertFalse(strict["provider"]["allow_fallbacks"])
        self.assertEqual(strict["provider"]["max_price"], {"prompt": 0.15, "completion": 0.5})
        self.assertEqual(strict["reasoning"]["effort"], "medium")
        self.assertEqual(bench.Model(specs["minimax-m4"], "k").wire([])["response_format"], {"type": "json_object"})
        self.assertEqual(bench.Model(specs["reference"], "k").wire([])["reasoning"]["effort"], "high")
        self.assertEqual(bench.Model(specs["gpt-6.1-terra"], "k").wire([])["provider"]["ignore"], ["openai/flex"])

    def test_account_limits_wait_and_model_errors_do_not(self):
        import io, urllib.error
        from unittest import mock
        ok = io.BytesIO(json.dumps({"choices": [{"finish_reason": "stop", "message": {"content": "{}"}}],
                                    "usage": {"cost": 0.01, "prompt_tokens": 1, "completion_tokens": 1}}).encode())

        def err(code, body):
            return urllib.error.HTTPError(bench.URL, code, "x", {"retry-after": "0"}, io.BytesIO(body.encode()))

        class Resp:
            def __init__(self, f): self.f = f
            def __enter__(self): return self.f
            def __exit__(self, *a): return False

        ledger = bench.Ledger(Path(self.tmp) / "l.json", 5)
        model = bench.Model(dict(bench.load_models()["glm-5.3-flash"], rpm=6000), "k")
        replies = [err(429, "rate"), err(402, '{"reason":"in_flight_budget_exhausted"}'), Resp(ok)]
        with mock.patch.object(bench.urllib.request, "urlopen", side_effect=lambda *a, **k: (
                (_ for _ in ()).throw(r) if isinstance(r := replies.pop(0), Exception) else r)), \
                mock.patch.object(bench.time, "sleep"):
            out = model.call([], ledger)
        self.assertEqual((out["issue"], out["attempts"]), (None, 3))
        replies = [err(500, "boom"), err(500, "boom")]
        with mock.patch.object(bench.urllib.request, "urlopen", side_effect=lambda *a, **k: (
                (_ for _ in ()).throw(replies.pop(0)))), mock.patch.object(bench.time, "sleep"):
            out = model.call([], ledger)
        self.assertEqual((out["issue"], out["attempts"]), ("http_error", bench.INITIAL_ATTEMPTS))

    def setUp(self):
        import tempfile
        self.tmp = tempfile.mkdtemp()

    def test_flex_opt_in(self):
        specs = bench.load_models()
        self.assertEqual(bench.Model(specs["gpt-6.1-terra-flex"], "k").wire([])["service_tier"], "flex")
        self.assertNotIn("service_tier", bench.Model(specs["gpt-6.1-terra"], "k").wire([]))

    def test_redact(self):
        self.assertNotIn("abc123", bench.redact("bad key sk-or-v1-abc123 here", "zzz"))


class ScoringTests(unittest.TestCase):
    def test_compare(self):
        c = bench.compare([(0, 60), (300, 360)], [(10, 60), (500, 530)])
        self.assertEqual((c["missed_s"], c["extra_s"], c["caught"], c["extra_breaks"]), (70.0, 30.0, 1, 1))
        opt = bench.compare([(0, 60)], [(0, 60), (100, 110)], optional=[(100, 110)])
        self.assertEqual((opt["extra_s"], opt["extra_breaks"]), (0.0, 0))
        self.assertEqual(bench.compare([], [])["missed_s"], 0)

    def test_corpus_loads(self):
        names = [i["name"] for i in bench.load_corpus()]
        self.assertIn("synthetic-promo-carousel", names)


if __name__ == "__main__":
    unittest.main()
