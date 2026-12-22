-- Index what event retirement and pruning look up under the write gate: an
-- event's deliveries and group members, an interest's deliveries, and events by
-- terminal_at. On a live database build each as CREATE INDEX CONCURRENTLY under
-- its name, outside a transaction, never from this file: a plain build blocks
-- the table's writers.
BEGIN;

CREATE INDEX n_delivery_event ON opencast.n_delivery(source,event_id);
CREATE INDEX n_delivery_interest ON opencast.n_delivery(interest_key);
CREATE INDEX n_group_member_event ON opencast.n_group_member(source,event_id);
CREATE INDEX n_event_terminal ON opencast.n_event(terminal_at);

COMMIT;
