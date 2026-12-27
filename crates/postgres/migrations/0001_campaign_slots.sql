-- Local development and conformance testing. The application owns the payload format.
CREATE TABLE campaign_slots (
    slot_id text PRIMARY KEY CHECK (slot_id ~ '^[0-9a-f]{32}$'),
    payload bytea NOT NULL CHECK (octet_length(payload) BETWEEN 1 AND 1048576),
    previous bytea
);
