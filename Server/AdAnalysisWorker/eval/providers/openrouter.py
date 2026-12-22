"""Open-weight and third-party models through OpenRouter chat completions.

`POST https://openrouter.ai/api/v1/chat/completions`, Bearer key (a bare
`sk-or-v1-...` key file). OpenRouter's catalogue price is the cheapest host,
often an fp4 quantization; each model here is pinned to its maker's own
endpoint (`provider.only`, no fallbacks) so the test measures the real model
at the price in `budget.PRICES`, and `provider.max_price` refuses any route
above that row. `data_collection: deny` keeps prompts away from hosts that
train on them; `require_parameters` refuses hosts that would ignore the
schema or the effort. Endpoint list and prices: 2026-12-04, from
`GET /api/v1/models/{id}/endpoints`.

`completion_tokens` includes reasoning (OpenAI semantics). No count endpoint:
input is estimated (bytes / 3). Hosts without structured outputs get
`json_object` and are validator-only.
"""

from __future__ import annotations

from .base import Adapter, canonical_turns, close_objects, http, single_text

URL = "https://openrouter.ai/api/v1/chat/completions"


class OpenRouterAdapter(Adapter):
    provider = "openrouter"
    route = "openrouter"
    supported_thinking = ("default", "low", "medium", "high")
    usage_notes = "output = completion_tokens (includes reasoning_tokens)"

    def __init__(self, model, vendor_model, *, host, price, strict_schema, **kwargs):
        super().__init__(model, vendor_model, **kwargs)
        self.host = host
        # (input, output) USD per million, the ledger row's rates.
        self.price = price
        self.strict_schema = strict_schema

    def provider_thinking(self, thinking):
        return None if thinking == "default" else {"reasoning": {"effort": thinking}}

    def build(self, canonical, thinking, max_output):
        instructions, turns = canonical_turns(canonical)
        messages = [{"role": "system", "content": instructions}] if instructions else []
        messages += [{"role": role, "content": text} for role, text in turns]
        if self.strict_schema:
            response_format = {
                "type": "json_schema",
                "json_schema": {
                    "name": "podcast_ad_breaks",
                    "strict": True,
                    "schema": close_objects(canonical["generationConfig"]["responseJsonSchema"]),
                },
            }
        else:
            response_format = {"type": "json_object"}
        wire = {
            "model": self.vendor_model,
            "messages": messages,
            "response_format": response_format,
            "max_tokens": max_output,
            "provider": {
                "only": [self.host],
                "allow_fallbacks": False,
                "require_parameters": True,
                "data_collection": "deny",
                "max_price": {"prompt": self.price[0], "completion": self.price[1]},
            },
        }
        if thinking != "default":
            wire["reasoning"] = {"effort": thinking, "exclude": True}
        return wire

    def call(self, wire, creds):
        return http(URL, wire, {"authorization": f"Bearer {creds['api_key']}"})

    def usage(self, raw):
        u = raw.get("usage")
        if not u or "prompt_tokens" not in u or "completion_tokens" not in u:
            return None
        cached = (u.get("prompt_tokens_details") or {}).get("cached_tokens") or 0
        reasoning = (u.get("completion_tokens_details") or {}).get("reasoning_tokens") or 0
        return {"input": u["prompt_tokens"], "cached": cached, "write": 0, "output": u["completion_tokens"], "reasoning": reasoning}

    def answer_text(self, raw):
        # OpenRouter can answer HTTP 200 with an error body (upstream failure).
        if raw.get("error"):
            raise ValueError("openrouter_error: " + str(raw["error"].get("message", raw["error"]))[:400])
        choices = raw.get("choices") or []
        if len(choices) != 1 or choices[0].get("finish_reason") != "stop":
            raise ValueError(
                "Incomplete or refused OpenRouter output ("
                + str(choices[0].get("finish_reason") if choices else "no choices")
                + ")"
            )
        message = choices[0].get("message") or {}
        if message.get("refusal"):
            raise ValueError("Refused OpenRouter output")
        return single_text([message.get("content") or ""])

    def finish_reason(self, raw):
        choices = raw.get("choices") or []
        return choices[0].get("finish_reason") if choices else None

    def describe(self):
        return {**super().describe(), "host": self.host}
