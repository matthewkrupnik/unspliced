use futures_util::{stream::FuturesUnordered, StreamExt};
use serde_json::json;
use std::rc::Rc;

use crate::analysis::{call_gemini_once, call_json_once, combine_usage, UpstreamError};
use crate::execution::{failure, Execution};
use crate::policy::{AnalysisPolicy, V3_INITIAL_ATTEMPTS, V3_THINKING};
use crate::promo_v3::{self, Output, Validation};
use crate::retry::{backoff_seconds, classify_http_status, RetryDecision};
use crate::types::{
    AdAnalysisRequest, AdAnalysisResponse, ErrorResponse, GeminiUsage, SCHEMA_VERSION,
};

struct WindowOutcome {
    output: Output,
    usage: Option<GeminiUsage>,
    notices: Vec<String>,
}

pub(crate) async fn run(
    request: AdAnalysisRequest,
    key: &str,
    policy: AnalysisPolicy,
    flex: bool,
    execution: Rc<Execution>,
) -> Result<AdAnalysisResponse, UpstreamError> {
    let windows = crate::v3_windowing::analysis_windows(&request);
    let single = windows.len() == 1;
    let mut remaining = windows.into_iter().enumerate();
    let mut pending = FuturesUnordered::new();
    for (index, window) in remaining
        .by_ref()
        .take(crate::v3_windowing::CONCURRENT_WINDOWS)
    {
        pending.push(analyze_window(
            index, window, key, policy, flex, &execution, single,
        ));
    }
    let mut outcomes = Vec::new();
    while let Some(outcome) = pending.next().await {
        match outcome {
            Ok(outcome) => outcomes.push(outcome),
            Err(error) => {
                execution.cancel();
                // Dropping the remaining futures aborts real fetch/body reads.
                // Already dispatched calls retain their unknown-usage charge.
                drop(pending);
                return Err(error);
            }
        }
        if let Some((index, window)) = remaining.next() {
            pending.push(analyze_window(
                index, window, key, policy, flex, &execution, single,
            ));
        }
    }
    outcomes.sort_by_key(|(index, _)| *index);
    let mut output = Output { spans: Vec::new() };
    let mut usage = None;
    let mut notices = Vec::new();
    for (_, mut outcome) in outcomes {
        output.spans.append(&mut outcome.output.spans);
        usage = combine_usage(usage, outcome.usage);
        notices.append(&mut outcome.notices);
    }
    // Multi-window global alarms have no isolated corrective scope. Stop with
    // evidence intact; never buy a blanket episode replay or publish a subset.
    let mut validated = promo_v3::validate(&request, output);
    if !validated.is_complete() {
        return Err(incomplete(&execution, policy, &validated.issues));
    }
    notices.append(&mut validated.notices);
    notices.sort();
    notices.dedup();
    Ok(AdAnalysisResponse {
        schema_version: SCHEMA_VERSION,
        request_id: request.request_id,
        model: policy.model(None).into(),
        policy: promo_v3::POLICY.into(),
        policy_revision: Some(policy.revision().into()),
        accounting: None,
        spans: validated.spans,
        warnings: notices,
        usage,
    })
}

async fn analyze_window(
    index: usize,
    window: AdAnalysisRequest,
    key: &str,
    policy: AnalysisPolicy,
    flex: bool,
    execution: &Execution,
    single: bool,
) -> Result<(usize, WindowOutcome), UpstreamError> {
    let payload = promo_v3::payload(&window, Some(V3_THINKING));
    let mut first = call(
        key,
        policy,
        &payload,
        index as u8 * 3,
        V3_INITIAL_ATTEMPTS,
        flex && policy == AnalysisPolicy::V3Terra,
        execution,
    )
    .await?;
    // A single-window global coverage/budget alarm gets the SAME one bounded
    // corrective opportunity as a receipt error, preserving both evidence gates.
    let validate = |output: Output| {
        if single {
            promo_v3::validate(&window, output)
        } else {
            promo_v3::validate_window(&window, output)
        }
    };
    let validation = first
        .output
        .as_ref()
        .map(|o| validate(o.clone()))
        .unwrap_or_else(|| Validation {
            issues: vec![first.issue.unwrap_or("v3_missing_output").into()],
            ..Validation::default()
        });
    if validation.is_complete() {
        return Ok((
            index,
            WindowOutcome {
                output: first.output.unwrap(),
                usage: first.usage,
                notices: validation.notices,
            },
        ));
    }
    if !promo_v3::repairable(&validation.issues) {
        return Err(incomplete(execution, policy, &validation.issues));
    }
    execution.check()?;
    let previous = first
        .output
        .as_ref()
        .map(|o| serde_json::to_value(o).unwrap())
        .unwrap_or(json!({"unusable_previous_output": true}));
    let corrective =
        promo_v3::repair_payload(payload, &previous, &validation.issues).map_err(failure)?;
    // A repair has a single attempt and no fallback slot: default tier only.
    let repaired = call(
        key,
        policy,
        &corrective,
        index as u8 * 3 + 2,
        crate::policy::V3_REPAIR_ATTEMPTS,
        false,
        execution,
    )
    .await?;
    let usage = combine_usage(first.usage.take(), repaired.usage);
    let Some(output) = repaired.output else {
        return Err(incomplete(
            execution,
            policy,
            &[repaired.issue.unwrap_or("v3_missing_output").into()],
        ));
    };
    let mut checked = validate(output.clone());
    if !promo_v3::preserves_verified_breaks(&validation, &checked)
        || first.output.as_ref().is_some_and(|old| {
            checked.is_complete() && !promo_v3::preserves_candidate_evidence(&window, old, &output)
        })
    {
        checked.issues.push("v3_repair_lost_candidate".into());
    }
    if !checked.is_complete() {
        return Err(incomplete(execution, policy, &checked.issues));
    }
    checked.notices.push("v3_semantic_repair".into());
    Ok((
        index,
        WindowOutcome {
            output,
            usage,
            notices: checked.notices,
        },
    ))
}

/// `flex_first` (Terra with `AD_ANALYSIS_OPENAI_FLEX=true` only): the
/// ladder's first attempt asks for OpenAI's flex tier and every later attempt
/// for the default tier (see `openai.rs`).
#[allow(clippy::too_many_arguments)]
async fn call(
    key: &str,
    policy: AnalysisPolicy,
    payload: &serde_json::Value,
    attempt_id: u8,
    attempts: usize,
    flex_first: bool,
    execution: &Execution,
) -> Result<promo_v3::ParsedResponse, UpstreamError> {
    let terra = policy == AnalysisPolicy::V3Terra;
    let model = policy.model(None);
    let gemini_url = crate::prompt::gemini_generate_content_url(model);
    let bearer = format!("Bearer {key}");
    for attempt in 0..attempts {
        let id = attempt_id + attempt as u8;
        let tier = crate::openai::service_tier(flex_first, attempt);
        let serialized = if terra {
            crate::openai::responses_payload(model, payload, tier)
                .ok_or_else(|| failure("v3_payload_unmappable"))?
                .to_string()
        } else {
            payload.to_string()
        };
        let estimate = (serialized.chars().count() as u64).div_ceil(4);
        execution.dispatch(id, estimate).await?;
        let timeout = execution.call_timeout()?;
        let started = crate::execution::now_ms();
        let reply = if terra {
            call_json_once(
                ("authorization", &bearer),
                crate::openai::RESPONSES_URL,
                &serialized,
                timeout,
            )
            .await
        } else {
            call_gemini_once(key, &gemini_url, &serialized, timeout).await
        };
        let response = reply.map(|reply| {
            let parsed = if terra {
                crate::openai::parse_response(&reply.text)
            } else {
                promo_v3::parse_response(&reply.text)
            };
            (parsed, reply)
        });
        // No transcript, API key, provider body, or caller identity in telemetry.
        let (status, outcome, usage) = match &response {
            Ok((parsed, reply)) => (Some(reply.status), "response", parsed.usage.as_ref()),
            Err(error) => (None, error.body.error.as_str(), None),
        };
        worker::console_log!(
            "{}",
            serde_json::json!({
                "event": "ad_analysis_attempt", "run_id": execution.run_id(),
                "policy_revision": policy.revision(), "model": model,
                "service_tier": terra.then_some(tier),
                "thinking": crate::policy::V3_THINKING, "attempt": id,
                "elapsed_ms": crate::execution::now_ms().saturating_sub(started),
                "timeout_ms": timeout.as_millis() as u64, "outcome": outcome,
                "upstream_status": status, "usage": usage,
            })
        );
        let delay = match response {
            Ok((parsed, reply)) => {
                // Record receipts before semantic validation, including failed
                // windows and non-2xx bodies that carry valid usage metadata.
                execution.receipt(id, parsed.usage.clone()).await?;
                if (200..300).contains(&reply.status) {
                    return Ok(parsed);
                }
                let decision = if terra {
                    crate::openai::classify_http_status(
                        reply.status,
                        reply.retry_after.as_deref(),
                        &reply.text,
                        tier == crate::openai::FLEX_TIER,
                    )
                } else {
                    let error = crate::gemini::parse_error_envelope(&reply.text);
                    classify_http_status(reply.status, reply.retry_after.as_deref(), error.as_ref())
                };
                match decision {
                    RetryDecision::HardQuota => return Err(failure("gemini_quota_exhausted")),
                    RetryDecision::DoNotRetry => return Err(failure("gemini_http_error")),
                    RetryDecision::Retry {
                        retry_after_seconds,
                    } => retry_after_seconds.unwrap_or_else(|| backoff_seconds(attempt + 1)),
                }
            }
            Err(error) => {
                if attempt + 1 == attempts {
                    return Err(error);
                }
                backoff_seconds(attempt + 1)
            }
        };
        if attempt + 1 == attempts {
            return Err(failure("gemini_retry_exhausted"));
        }
        execution.backoff(delay).await?;
    }
    Err(failure("gemini_retry_exhausted"))
}

fn incomplete(execution: &Execution, policy: AnalysisPolicy, issues: &[String]) -> UpstreamError {
    // Codes/IDs only; bounded independently of provider/transcript size.
    worker::console_error!(
        "{}",
        serde_json::json!({
            "event": "ad_analysis_incomplete", "run_id": execution.run_id(),
            "policy_revision": policy.revision(),
            "issues": issues.iter().take(64).collect::<Vec<_>>(),
        })
    );
    UpstreamError {
        status: 422,
        body: ErrorResponse::new("ad_analysis_incomplete"),
    }
}
