use opencast_ad_analysis_worker::{
    openai::{self, DEFAULT_TIER, FLEX_TIER},
    promo_v3,
    retry::RetryDecision,
    types::AdAnalysisRequest,
};
use serde_json::{json, Value};

fn carousel() -> AdAnalysisRequest {
    serde_json::from_str(include_str!("../eval/fixtures/promo-carousel.json")).unwrap()
}

fn answer_body() -> String {
    let doc: Value = serde_json::from_str(include_str!(
        "fixtures/openai_responses_carousel_answer.json"
    ))
    .unwrap();
    doc["body"].as_str().unwrap().to_string()
}

#[test]
fn request_matches_the_apps_qualified_wire() {
    let fixture: Value = serde_json::from_str(include_str!(
        "fixtures/openai_responses_carousel_window.json"
    ))
    .unwrap();
    let mut expected = fixture["wire"].clone();
    // App-only option (explicit prompt-cache control); the Worker omits it.
    expected
        .as_object_mut()
        .unwrap()
        .remove("prompt_cache_options");
    let payload = promo_v3::payload(&carousel(), Some("medium"));
    let body = openai::responses_payload("gpt-6.1-sol", &payload, DEFAULT_TIER).unwrap();
    assert_eq!(body, expected);
    let flex = openai::responses_payload("gpt-6.1-terra", &payload, FLEX_TIER).unwrap();
    assert_eq!(flex["service_tier"], "flex");
    assert_eq!(flex["model"], "gpt-6.1-terra");
}

#[test]
fn repair_turns_become_assistant_and_user_messages() {
    let payload = promo_v3::payload(&carousel(), Some("medium"));
    let repair = promo_v3::repair_payload(
        payload,
        &json!({"spans": []}),
        &["v3_boundary_receipt_mismatch:10-50".to_string()],
    )
    .unwrap();
    let body = openai::responses_payload("gpt-6.1-terra", &repair, DEFAULT_TIER).unwrap();
    let input = body["input"].as_array().unwrap();
    assert_eq!(input.len(), 3);
    assert_eq!(
        input[1],
        json!({"role": "assistant", "content": "{\"spans\":[]}"})
    );
    assert_eq!(input[2]["role"], "user");
    assert!(input[2]["content"]
        .as_str()
        .unwrap()
        .starts_with("The previous answer failed validation."));
}

#[test]
fn only_a_ladders_first_attempt_asks_for_flex() {
    assert_eq!(openai::service_tier(true, 0), FLEX_TIER);
    assert_eq!(openai::service_tier(true, 1), DEFAULT_TIER);
    assert_eq!(openai::service_tier(false, 0), DEFAULT_TIER);
}

#[test]
fn recorded_answer_parses_and_validates() {
    let parsed = openai::parse_response(&answer_body());
    assert_eq!(parsed.issue, None);
    let usage = parsed.usage.unwrap();
    assert_eq!(
        (
            usage.prompt_token_count,
            usage.candidates_token_count,
            usage.thoughts_token_count,
            usage.total_token_count
        ),
        (2101, 246, 326, 2673)
    );
    let validation = promo_v3::validate(&carousel(), parsed.output.unwrap());
    assert!(validation.is_complete(), "{:?}", validation.issues);
    assert_eq!(validation.spans.len(), 3);
}

fn body_with(status: &str, output: Value) -> String {
    json!({"status": status, "output": output,
           "usage": {"input_tokens": 10, "output_tokens": 4,
                     "output_tokens_details": {"reasoning_tokens": 3}}})
    .to_string()
}

fn message(parts: Value) -> Value {
    json!([{"type": "reasoning", "status": "completed", "summary": []},
           {"type": "message", "status": "completed", "content": parts}])
}

#[test]
fn unfinished_refused_and_ambiguous_answers_keep_usage_but_no_output() {
    let text = |t: &str| json!([{"type": "output_text", "text": t}]);
    let cases = [
        (
            body_with("incomplete", message(text("{\"spans\":[]}"))),
            "v3_incomplete_generation",
        ),
        (body_with("failed", json!([])), "v3_incomplete_generation"),
        (
            body_with(
                "completed",
                message(json!([{"type": "refusal", "refusal": "no"}])),
            ),
            "v3_incomplete_generation",
        ),
        (
            body_with(
                "completed",
                message(json!([{"type": "output_text", "text": "{\"spans\":[]}"},
                               {"type": "output_text", "text": "{\"spans\":[]}"}])),
            ),
            "v3_invalid_answer_text",
        ),
        (
            body_with("completed", message(text("{\"spans\": ["))),
            "v3_malformed_model_json",
        ),
        (
            body_with("completed", message(text("{\"spans\":[],\"x\":1}"))),
            "v3_malformed_model_json",
        ),
        (
            body_with(
                "completed",
                json!([{"type": "message", "status": "in_progress", "content": []}]),
            ),
            "v3_incomplete_generation",
        ),
    ];
    for (body, issue) in cases {
        let parsed = openai::parse_response(&body);
        assert!(parsed.output.is_none(), "{body}");
        assert_eq!(parsed.issue, Some(issue), "{body}");
        let usage = parsed.usage.unwrap();
        assert_eq!(
            (usage.candidates_token_count, usage.thoughts_token_count),
            (1, 3)
        );
    }
    let parsed = openai::parse_response("not json");
    assert_eq!(parsed.issue, Some("v3_malformed_response"));
    assert!(parsed.usage.is_none());
    let ok = openai::parse_response(&body_with("completed", message(text("{\"spans\":[]}"))));
    assert_eq!(ok.issue, None);
    assert!(ok.output.unwrap().spans.is_empty());
}

#[test]
fn flex_refusals_fall_back_at_once_and_quota_is_hard() {
    let quota = r#"{"error":{"type":"insufficient_quota","code":"insufficient_quota"}}"#;
    let busy = r#"{"error":{"type":"rate_limit_error","code":"rate_limit_exceeded"}}"#;
    assert_eq!(
        openai::classify_http_status(429, Some("7"), quota, true),
        RetryDecision::HardQuota
    );
    assert_eq!(
        openai::classify_http_status(429, Some("7"), busy, true),
        RetryDecision::Retry {
            retry_after_seconds: Some(0)
        }
    );
    assert_eq!(
        openai::classify_http_status(429, Some("7"), busy, false),
        RetryDecision::Retry {
            retry_after_seconds: Some(7)
        }
    );
    assert_eq!(
        openai::classify_http_status(503, None, "", true),
        RetryDecision::Retry {
            retry_after_seconds: None
        }
    );
    for status in [400, 401, 403, 404] {
        assert_eq!(
            openai::classify_http_status(status, None, busy, true),
            RetryDecision::DoNotRetry
        );
    }
}
