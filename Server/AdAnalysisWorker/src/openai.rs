//! OpenAI Responses transport for the v3 policy on GPT-6.1 Terra.
//!
//! The request and answer shapes mirror the app's own-key transport
//! (`OpenAIResponsesMapping.swift`), which is what the model was qualified
//! on: the Gemini-shaped v3 payload is translated, never re-prompted.
//! Failure codes stay the shipped `gemini_*` names: released apps classify
//! only those.
use serde_json::{json, Value};

use crate::promo_v3::{self, Output, ParsedResponse};
use crate::retry::{parse_retry_after_seconds, RetryDecision};
use crate::types::GeminiUsage;

pub const RESPONSES_URL: &str = "https://api.openai.com/v1/responses";
pub const SCHEMA_NAME: &str = "podcast_ad_breaks";
/// Half price, lower priority: OpenAI may queue it or refuse it with a 429
/// when busy. Only a window's first attempt asks for it.
pub const FLEX_TIER: &str = "flex";
pub const DEFAULT_TIER: &str = "default";

/// The service tier for one attempt of a ladder. A flex refusal or timeout is
/// retried on the default tier by the ladder's next attempt, so flex never
/// costs a window more than one extra (unbilled or abandoned) try.
pub fn service_tier(flex_first: bool, attempt: usize) -> &'static str {
    if flex_first && attempt == 0 {
        FLEX_TIER
    } else {
        DEFAULT_TIER
    }
}

/// Translate a promo_v3 Gemini payload (initial or repair) into a Responses
/// body. `None` only for a payload this module never builds.
pub fn responses_payload(model: &str, payload: &Value, service_tier: &str) -> Option<Value> {
    let contents = payload["contents"].as_array()?;
    let mut input = Vec::with_capacity(contents.len());
    for (index, message) in contents.iter().enumerate() {
        let text = message["parts"][0]["text"].as_str()?;
        let role = if message["role"] == "model" {
            "assistant"
        } else {
            "user"
        };
        input.push(if index == 0 {
            json!({"role": role, "content": [{"type": "input_text", "text": text}]})
        } else {
            json!({"role": role, "content": text})
        });
    }
    let config = &payload["generationConfig"];
    let mut body = json!({
        "model": model,
        "input": input,
        "text": {"format": {
            "type": "json_schema",
            "name": SCHEMA_NAME,
            "strict": true,
            "schema": config["responseJsonSchema"].clone(),
        }},
        "max_output_tokens": config["maxOutputTokens"].clone(),
        "tools": [],
        "store": false,
        "background": false,
        "service_tier": service_tier,
    });
    if let Some(level) = config["thinkingConfig"]["thinkingLevel"].as_str() {
        body["reasoning"] = json!({"effort": level});
    }
    if let Some(instructions) = payload["systemInstruction"]["parts"][0]["text"].as_str() {
        body["instructions"] = json!(instructions);
    }
    Some(body)
}

/// The same contract as `promo_v3::parse_response`: never accept output
/// from an unfinished, refused, or failed response, but keep its usage.
pub fn parse_response(body: &str) -> ParsedResponse {
    let mut result = ParsedResponse {
        output: None,
        usage: None,
        issue: Some("v3_malformed_response"),
    };
    let Ok(root) = serde_json::from_str::<Value>(body) else {
        return result;
    };
    result.usage = usage(&root["usage"]);
    let finished = root["status"] == "completed"
        && root["error"].is_null()
        && root["incomplete_details"].is_null();
    if !finished {
        result.issue = Some("v3_incomplete_generation");
        return result;
    }
    let Some(items) = root["output"].as_array() else {
        return result;
    };
    let mut texts = Vec::new();
    for item in items {
        if !item["status"].is_null() && item["status"] != "completed" {
            result.issue = Some("v3_incomplete_generation");
            return result;
        }
        if item["type"] != "message" {
            continue;
        }
        let Some(parts) = item["content"].as_array() else {
            return result;
        };
        for part in parts {
            match (part["type"].as_str(), part["text"].as_str()) {
                (Some("output_text"), Some(text)) if !text.trim().is_empty() => texts.push(text),
                (Some("output_text"), Some(_)) => {}
                (Some("refusal"), _) => {
                    result.issue = Some("v3_incomplete_generation");
                    return result;
                }
                _ => return result,
            }
        }
    }
    if texts.len() != 1 || texts[0].len() > promo_v3::MAX_MODEL_JSON_BYTES {
        result.issue = Some("v3_invalid_answer_text");
        return result;
    }
    result.output = serde_json::from_str::<Output>(texts[0]).ok();
    result.issue = result.output.is_none().then_some("v3_malformed_model_json");
    result
}

/// Responses usage in the Worker's Gemini-named receipt shape: reasoning is
/// inside `output_tokens` and billed at the output price.
fn usage(value: &Value) -> Option<GeminiUsage> {
    let input = value["input_tokens"].as_u64()?;
    let output = value["output_tokens"].as_u64()?;
    let reasoning = value["output_tokens_details"]["reasoning_tokens"]
        .as_u64()
        .unwrap_or(0);
    Some(GeminiUsage {
        prompt_token_count: input,
        candidates_token_count: output.saturating_sub(reasoning),
        thoughts_token_count: reasoning,
        total_token_count: input.saturating_add(output.max(reasoning)),
    })
}

/// Retry policy for a non-2xx Responses reply. A flex attempt refused for
/// capacity retries at once on the default tier (the next attempt).
pub fn classify_http_status(
    status: u16,
    retry_after: Option<&str>,
    body: &str,
    flex: bool,
) -> RetryDecision {
    let error = serde_json::from_str::<Value>(body).unwrap_or(Value::Null);
    let code = |field| error["error"][field].as_str().unwrap_or_default();
    let retry_after_seconds = retry_after.and_then(parse_retry_after_seconds);
    match status {
        429 if code("code") == "insufficient_quota" || code("type") == "insufficient_quota" => {
            RetryDecision::HardQuota
        }
        429 if flex => RetryDecision::Retry {
            retry_after_seconds: Some(0),
        },
        429 | 500 | 502 | 503 | 504 => RetryDecision::Retry {
            retry_after_seconds,
        },
        _ => RetryDecision::DoNotRetry,
    }
}
