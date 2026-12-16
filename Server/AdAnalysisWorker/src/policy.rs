//! A serving policy is a pinned prompt/validator/model bundle, not a free model
//! toggle. Changing it also changes the cache namespace; v2 remains the default.
use crate::{promo_v3, types::AdAnalysisRequest};

pub const POLICY_ENV_VAR: &str = "AD_ANALYSIS_POLICY";
/// Picks the v3 model: `gemini-3.8-flash` serves Gemini; any other value,
/// or none, serves GPT-6.1 Terra (2026-12-04 OpenRouter bench).
pub const V3_MODEL_ENV_VAR: &str = "AD_ANALYSIS_V3_MODEL";
pub const V3_MODEL: &str = "gemini-3.8-flash";
pub const V3_TERRA_MODEL: &str = "gpt-6.1-terra";
/// Terra's own namespace: same prompt and validator, different model and
/// transport (OpenAI Responses). The service tier is not part of it: flex
/// and default serve the same model, so their results are interchangeable.
pub const V3_TERRA_REVISION: &str = "2026-12-15.1-terra-medium";
/// Before sponsored interviews that are the episode stopped counting as ads.
pub const V3_TERRA_PREVIOUS_REVISION: &str = "2026-12-04.1-terra-medium";
/// `true` makes each Terra window's first attempt ask for OpenAI's flex
/// tier; anything else, or nothing, uses the default tier throughout.
pub const OPENAI_FLEX_ENV_VAR: &str = "AD_ANALYSIS_OPENAI_FLEX";

pub fn openai_flex(value: Option<&str>) -> bool {
    value.map(str::trim) == Some("true")
}
/// Bump for any deployed prompt/validator/model-setting change, even when
/// schema stays v3. Transport changes also isolate cached failures.
pub const V3_REVISION: &str = "2026-10-20.2-medium-timeout";
pub const V3_LOW_REVISION: &str = "2026-10-20.1-low-thinking";
pub const V3_DAI_REVISION: &str = "2026-09-24.1-dai-budget";
/// Previous revisions' handles stay addressable for their lifetime.
pub const V3_RECOVERY_REVISION: &str = "2026-09-11.2-recovery";
pub const V3_PREVIOUS_REVISION: &str = "2026-09-11.1-word-boundaries";
pub const V3_INITIAL_ATTEMPTS: usize = 2;
pub const V3_REPAIR_ATTEMPTS: usize = 1;
pub const V3_MAX_BACKOFF_SECONDS: u64 = 10;
pub const V3_EXECUTION_SECONDS: u64 = 570;
pub const V3_THINKING: &str = "medium";
pub const V3_MAX_CALL_SECONDS: u64 = 120;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum AnalysisPolicy {
    V2,
    /// promo_ad_breaks_v3 on Gemini 3.8 Flash.
    V3,
    /// promo_ad_breaks_v3 on GPT-6.1 Terra.
    V3Terra,
}

impl AnalysisPolicy {
    pub fn resolve(value: Option<&str>, v3_model: Option<&str>) -> Self {
        match value.map(str::trim) {
            Some(promo_v3::POLICY) if v3_model.map(str::trim) == Some(V3_MODEL) => Self::V3,
            Some(promo_v3::POLICY) => Self::V3Terra,
            _ => Self::V2,
        }
    }

    pub fn is_v3(self) -> bool {
        self != Self::V2
    }

    /// The Wrangler secret holding the serving model's provider key.
    pub fn api_key_secret(self) -> &'static str {
        match self {
            Self::V3Terra => "OPENAI_API_KEY",
            Self::V2 | Self::V3 => "GEMINI_API_KEY",
        }
    }

    /// The revision recorded in accounting, failures and telemetry.
    pub fn revision(self) -> &'static str {
        match self {
            Self::V2 => crate::types::POLICY_NAME,
            Self::V3 => V3_REVISION,
            Self::V3Terra => V3_TERRA_REVISION,
        }
    }

    pub fn model(self, v2_override: Option<&str>) -> &'static str {
        match self {
            Self::V2 => crate::types::resolve_gemini_model(v2_override),
            Self::V3 => V3_MODEL,
            Self::V3Terra => V3_TERRA_MODEL,
        }
    }

    pub fn job_object_name(self, id: &str) -> String {
        match self {
            Self::V2 => crate::job::job_object_name(id),
            Self::V3 => format!("ad-analysis:v3:{V3_REVISION}:flash38-medium:w800:r1:job:{id}"),
            Self::V3Terra => {
                format!("ad-analysis:v3:{V3_TERRA_REVISION}:terra61-medium:w800:r1:job:{id}")
            }
        }
    }

    pub fn job_handle(self, fingerprint: &str) -> String {
        match self {
            Self::V2 => fingerprint.to_string(),
            Self::V3 => format!("a3.20261020b.{fingerprint}"),
            Self::V3Terra => format!("a3.20261215t.{fingerprint}"),
        }
    }

    /// Allocate the finite wall budget across worst-case waves, including the
    /// transport retry and semantic repair. A short episode can wait for a
    /// valid medium-thinking response without extending the whole-job deadline.
    pub fn call_timeout_seconds(self, segment_count: usize) -> u64 {
        if self == Self::V2 {
            return crate::retry::GEMINI_CALL_TIMEOUT_SECONDS;
        }
        let waves = crate::v3_windowing::window_count(segment_count)
            .div_ceil(crate::v3_windowing::CONCURRENT_WINDOWS) as u64;
        let backoff = V3_MAX_BACKOFF_SECONDS * (V3_INITIAL_ATTEMPTS - 1) as u64;
        ((V3_EXECUTION_SECONDS / waves).saturating_sub(backoff)
            / (V3_INITIAL_ATTEMPTS + V3_REPAIR_ATTEMPTS) as u64)
            .min(V3_MAX_CALL_SECONDS)
    }

    /// Finite execution allowance, distinct from the 120k SOURCE request cap.
    /// This is not debited at admission: only individually reserved attempts
    /// consume input quota. Output/thinking receipts remain separate telemetry.
    pub fn admission_tokens(self, request: &AdAnalysisRequest, legacy: u64) -> u64 {
        if self == Self::V2 {
            return legacy;
        }
        crate::v3_windowing::analysis_windows(request)
            .iter()
            .map(|window| {
                let chars = promo_v3::payload(window, Some(V3_THINKING))
                    .to_string()
                    .chars()
                    .count() as u64;
                let initial = chars.div_ceil(4);
                // A repair includes one bounded previous answer plus bounded
                // ID-only feedback. No provider response or user text is logged.
                // Both bounded strings are nested in JSON text fields:
                // quotes/backslashes can double their serialized size.
                let feedback = (2
                    * (promo_v3::MAX_MODEL_JSON_BYTES as u64
                        + promo_v3::MAX_REPAIR_FEEDBACK_BYTES as u64)
                    + 4096) // message framing headroom
                    .div_ceil(4);
                initial * (V3_INITIAL_ATTEMPTS + V3_REPAIR_ATTEMPTS) as u64 + feedback
            })
            .sum()
    }
}

/// Only known routing tags select bundles: each tag maps to exactly one
/// revision namespace, and old tags keep resolving for their jobs' lifetimes.
/// Untagged polls probe the pre-handle namespaces plus the serving v3 one.
/// No arbitrary DO names.
pub fn poll_object_names(handle: &str, serving: AnalysisPolicy) -> Option<Vec<String>> {
    if let Some(fingerprint) = handle.strip_prefix("a3.20261215t.") {
        return crate::job::valid_fingerprint(fingerprint)
            .then(|| vec![AnalysisPolicy::V3Terra.job_object_name(fingerprint)]);
    }
    if let Some(fingerprint) = handle.strip_prefix("a3.20261204t.") {
        return crate::job::valid_fingerprint(fingerprint).then(|| {
            vec![format!(
                "ad-analysis:v3:{V3_TERRA_PREVIOUS_REVISION}:terra61-medium:w800:r1:job:{fingerprint}"
            )]
        });
    }
    if let Some(fingerprint) = handle.strip_prefix("a3.20261020b.") {
        return crate::job::valid_fingerprint(fingerprint)
            .then(|| vec![AnalysisPolicy::V3.job_object_name(fingerprint)]);
    }
    if let Some(fingerprint) = handle.strip_prefix("a3.20261020a.") {
        return crate::job::valid_fingerprint(fingerprint)
            .then(|| vec![low_v3_object_name(fingerprint)]);
    }
    if let Some(fingerprint) = handle.strip_prefix("a3.20260924a.") {
        return crate::job::valid_fingerprint(fingerprint)
            .then(|| vec![dai_v3_object_name(fingerprint)]);
    }
    if let Some(fingerprint) = handle.strip_prefix("a3.20260911b.") {
        return crate::job::valid_fingerprint(fingerprint).then(|| {
            vec![format!(
                "ad-analysis:v3:{V3_RECOVERY_REVISION}:flash38-medium:w800:r1:job:{fingerprint}"
            )]
        });
    }
    if let Some(fingerprint) = handle.strip_prefix("a3.20260911a.") {
        return crate::job::valid_fingerprint(fingerprint)
            .then(|| vec![legacy_v3_object_name(fingerprint)]);
    }
    if handle.starts_with("a3.") || !crate::job::valid_fingerprint(handle) {
        return None;
    }
    // Untagged clients submit to today's namespace. A superseded current
    // namespace leaves this list (as 0911.2 did at the 09-24 bump): its retained
    // record would make every resubmitted fingerprint 409 ambiguous. So only
    // the serving v3 model's namespace is probed, never both.
    let current_v3 = if serving == AnalysisPolicy::V3Terra {
        AnalysisPolicy::V3Terra
    } else {
        AnalysisPolicy::V3
    };
    Some(vec![
        crate::job::job_object_name(handle),
        legacy_v3_object_name(handle),
        current_v3.job_object_name(handle),
    ])
}

fn dai_v3_object_name(fingerprint: &str) -> String {
    format!("ad-analysis:v3:{V3_DAI_REVISION}:flash38-medium:w800:r1:job:{fingerprint}")
}

fn legacy_v3_object_name(fingerprint: &str) -> String {
    format!("ad-analysis:v3:{V3_PREVIOUS_REVISION}:flash38-medium:w800:r1:job:{fingerprint}")
}

fn low_v3_object_name(fingerprint: &str) -> String {
    format!("ad-analysis:v3:{V3_LOW_REVISION}:flash38-low:w800:r1:job:{fingerprint}")
}
