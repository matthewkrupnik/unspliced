use super::{
    db::*,
    wire::{int, string, TOMBSTONE_SECONDS},
};
use crate::database::slice_e::{self, Operation as EOperation};
use serde::Serialize;
use serde_json::json;
use worker::{BatchMessageBuilder, Env, Result};

/// Queues accepts 100 messages and 256 KB per batch; a wakeup is under 300 bytes.
const QUEUE_BATCH: usize = 100;

// A struct serializes as a JS object. serde_json::Value maps become JS Map
// through serde-wasm-bindgen, which Queue JSON encoding would erase to {}.
#[derive(Clone, Serialize)]
struct Wakeup<'a> {
    schema_version: u8,
    environment: String,
    source: &'a str,
    id: &'a str,
    generation: i64,
}
fn wakeup<'a>(env: &Env, source: &'a str, id: &'a str, generation: i64) -> Wakeup<'a> {
    Wakeup {
        schema_version: 1,
        environment: lane(env),
        source,
        id,
        generation,
    }
}

pub async fn enqueue(
    env: &Env,
    binding: &str,
    source: &str,
    id: &str,
    generation: i64,
) -> Result<()> {
    env.queue(binding)?
        .send(wakeup(env, source, id, generation))
        .await
}
/// A failed batch is only logged: its durable rows stay due for the next pass.
async fn enqueue_all(env: &Env, binding: &str, kind: &str, wakeups: &[Wakeup<'_>]) {
    for chunk in wakeups.chunks(QUEUE_BATCH) {
        let sent = match env.queue(binding) {
            Ok(queue) => {
                queue
                    .send_batch(BatchMessageBuilder::new().messages(chunk.to_vec()).build())
                    .await
            }
            Err(error) => Err(error),
        };
        if sent.is_err() {
            worker::console_warn!("notification {kind} enqueue failed count={}", chunk.len());
        }
    }
}
pub async fn failed(
    db: &crate::database::Authority,
    kind: &str,
    source: &str,
    id: &str,
    lease: &str,
) -> Result<()> {
    if kind == "event" {
        slice_e::execute(
            db,
            EOperation::FailedEvent {
                source: source.into(),
                event: id.into(),
                now: now(),
                lease: lease.into(),
            },
        )
        .await?;
    } else {
        slice_e::execute(
            db,
            EOperation::FailedDelivery {
                delivery: id.into(),
                now: now(),
                lease: lease.into(),
            },
        )
        .await?;
    }
    worker::console_warn!("notification handling failure kind={}", kind);
    Ok(())
}
pub async fn reconcile(env: &Env, db: crate::database::Authority) -> Result<()> {
    // Events and deliveries each get a whole handler budget inside the caller's
    // outer cap, so a backlog of events cannot leave the deliveries without one.
    let budget = || {
        db.capped_at(crate::database::Authority::default_deadline(
            crate::polling::timing::now_ms(),
        ))
    };
    let t = now();
    let events = budget();
    slice_e::execute(&events, EOperation::RecoverLeases { now: t }).await?;
    slice_e::execute(&events, EOperation::ExpireDeliveries { now: t }).await?;
    slice_e::execute(&events, EOperation::ExpireEvents { now: t }).await?;
    let due = slice_e::execute(&events, EOperation::ReadDueEvents { now: t })
        .await?
        .rows();
    let wakeups: Vec<_> = due
        .iter()
        .map(|row| wakeup(env, string(row, "source"), string(row, "event_id"), 1))
        .collect();
    enqueue_all(env, "EVENT_QUEUE", "event", &wakeups).await;
    let db = budget();
    // Independent bounded scans reserve capacity for each lane during catch-up.
    for (binding, switch) in [
        ("EPISODE_DELIVERY_QUEUE", "episode_send"),
        ("JOB_DELIVERY_QUEUE", "job_send"),
    ] {
        if !crate::database::permitted(env, &db, switch).await? {
            continue;
        }
        let work = slice_e::execute(
            &db,
            EOperation::ReadDueDeliveries {
                now: t,
                episode: binding == "EPISODE_DELIVERY_QUEUE",
            },
        )
        .await?
        .rows();
        let wakeups: Vec<_> = work
            .iter()
            .map(|row| {
                wakeup(
                    env,
                    string(row, "source"),
                    string(row, "delivery_id"),
                    int(row, "interest_generation"),
                )
            })
            .collect();
        enqueue_all(env, binding, "delivery", &wakeups).await;
    }
    // Terminal receipts keep only immutable digests/IDs. Source replay cannot
    // extend expiry; the ingress rejects old timestamps even after receipt GC.
    slice_e::execute(&db, EOperation::TerminalizeEvents { now: t }).await?;
    // The keyed deletion fence has a fixed seven-day privacy lifetime; pruning
    // it is user erasure, independent of the periodic cleanup feature switch.
    slice_e::execute(&db, EOperation::ExpireDeletedInstalls { now: t }).await?;
    if crate::database::permitted(env, &db, "cleanup").await? {
        // One event's failed retirement must not stall the others or the
        // housekeeping below; the event stays terminal for a later pass.
        let mut failed = 0;
        let mut last = None;
        for e in slice_e::execute(
            &db,
            EOperation::ReadTerminalEvents {
                before: t - TOMBSTONE_SECONDS,
            },
        )
        .await?
        .rows()
        {
            let source = string(&e, "source");
            if let Err(error) = slice_e::execute(
                &db,
                EOperation::RetireEvent {
                    source: source.into(),
                    event: string(&e, "event_id").into(),
                },
            )
            .await
            {
                failed += 1;
                // The fixed storage token (operation, kind, outcome), never feed data.
                last = Some((error.to_string(), source.to_owned()));
            }
        }
        if let Some((error, source)) = last {
            worker::console_warn!(
                "notification retire failed count={} last_error={} source={}",
                failed,
                error,
                source
            );
        }
    }
    if crate::database::permitted(env, &db, "cleanup").await? {
        slice_e::execute(&db, EOperation::ExpireTickets { now: t }).await?;
        slice_e::execute(
            &db,
            EOperation::RetireJobInterests {
                before: t - TOMBSTONE_SECONDS,
            },
        )
        .await?;
        // Later observation passes own history/snapshot GC. Only prune empty
        // identities here, after 30 days with no interested installations.
        slice_e::execute(
            &db,
            EOperation::PruneFeeds {
                before: t - TOMBSTONE_SECONDS,
            },
        )
        .await?;
    }
    let work = slice_e::execute(&db, EOperation::ReadDeliverySummary)
        .await?
        .rows();
    let events = slice_e::execute(&db, EOperation::ReadEventSummary)
        .await?
        .first();
    let circuit = slice_e::execute(&db, EOperation::ReadCircuit)
        .await?
        .first();
    worker::console_log!(
        "{}",
        json!({"event":"notification_reconciliation","delivery":work,"fanout":events,"circuit":circuit})
    );
    Ok(())
}

/// Re-enqueue due episode deliveries after an operator resumes a feed. The
/// durable rows remain the source of truth; this only restores queue wakeups
/// that were intentionally suppressed while `send_paused=1`.
pub async fn requeue_feed(env: &Env, db: &crate::database::Authority, feed_id: &str) -> Result<()> {
    let t = now();
    for row in slice_e::execute(
        db,
        EOperation::ReadFeedDeliveries {
            feed: feed_id.into(),
            now: t,
        },
    )
    .await?
    .rows()
    {
        if enqueue(
            env,
            "EPISODE_DELIVERY_QUEUE",
            string(&row, "source"),
            string(&row, "delivery_id"),
            int(&row, "interest_generation"),
        )
        .await
        .is_err()
        {
            worker::console_warn!("notification delivery requeue failed");
        }
    }
    Ok(())
}
