-- Repair the schema dependencies used exclusively by the scheduled-workflow
-- scanner and durable fire claim.
--
-- `scheduled_workflow_fires` was introduced in the consolidated 0001 schema,
-- so a brownfield deployment whose migration history was stamped or whose
-- schema was restored incompletely can still serve workflow definitions and
-- manual triggers while every scheduler tick fails at its first scheduler-
-- only query. Keep this additive and idempotent so operators can apply it to
-- an existing deployment without rewriting the checksum-frozen 0001.

ALTER TABLE communities ADD COLUMN IF NOT EXISTS archived_at TIMESTAMPTZ;

CREATE TABLE IF NOT EXISTS scheduled_workflow_fires (
    community_id    UUID NOT NULL REFERENCES communities(id),
    workflow_id     UUID NOT NULL,
    scheduled_for   TIMESTAMPTZ NOT NULL,
    claimed_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    workflow_run_id UUID,
    PRIMARY KEY (community_id, workflow_id, scheduled_for),
    FOREIGN KEY (community_id, workflow_id)
        REFERENCES workflows (community_id, id) ON DELETE CASCADE,
    FOREIGN KEY (community_id, workflow_run_id)
        REFERENCES workflow_runs (community_id, id) ON DELETE NO ACTION
);

ALTER TABLE scheduled_workflow_fires
    ADD COLUMN IF NOT EXISTS workflow_run_id UUID;

ALTER TABLE scheduled_workflow_fires
    ADD COLUMN IF NOT EXISTS claimed_at TIMESTAMPTZ NOT NULL DEFAULT NOW();

CREATE UNIQUE INDEX IF NOT EXISTS idx_scheduled_workflow_fires_claim_key
    ON scheduled_workflow_fires (community_id, workflow_id, scheduled_for);

CREATE INDEX IF NOT EXISTS idx_scheduled_fires_claimed_at
    ON scheduled_workflow_fires (claimed_at);

-- A table restored from an intermediate scheduler schema may have the columns
-- but lack the composite foreign keys required to keep claims tenant-bound.
-- Add the constraints only when an equivalent definition is absent; the
-- consolidated 0001 constraints are intentionally left untouched.
DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM pg_constraint
        WHERE conrelid = 'scheduled_workflow_fires'::regclass
          AND contype = 'f'
          AND pg_get_constraintdef(oid) LIKE
              'FOREIGN KEY (community_id, workflow_id) REFERENCES workflows(community_id, id)%'
    ) THEN
        ALTER TABLE scheduled_workflow_fires
            ADD CONSTRAINT scheduled_workflow_fires_workflow_fk
            FOREIGN KEY (community_id, workflow_id)
            REFERENCES workflows (community_id, id) ON DELETE CASCADE;
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM pg_constraint
        WHERE conrelid = 'scheduled_workflow_fires'::regclass
          AND contype = 'f'
          AND pg_get_constraintdef(oid) LIKE
              'FOREIGN KEY (community_id, workflow_run_id) REFERENCES workflow_runs(community_id, id)%'
    ) THEN
        ALTER TABLE scheduled_workflow_fires
            ADD CONSTRAINT scheduled_workflow_fires_run_fk
            FOREIGN KEY (community_id, workflow_run_id)
            REFERENCES workflow_runs (community_id, id) ON DELETE NO ACTION;
    END IF;
END
$$;
