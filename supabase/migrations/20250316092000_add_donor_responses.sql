-- Add accepted_donor_id to emergency_requests if not exists
DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_name = 'emergency_requests' 
        AND column_name = 'accepted_donor_id'
    ) THEN
        ALTER TABLE emergency_requests
        ADD COLUMN accepted_donor_id uuid REFERENCES donors(id);
    END IF;
END $$;

-- Create donor_responses table if it doesn't exist
CREATE TABLE IF NOT EXISTS donor_responses (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    request_id uuid REFERENCES emergency_requests NOT NULL,
    donor_id uuid REFERENCES donors NOT NULL,
    created_at timestamptz DEFAULT now(),
    updated_at timestamptz DEFAULT now()
);

-- Add status column if it doesn't exist
DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_name = 'donor_responses' 
        AND column_name = 'status'
    ) THEN
        ALTER TABLE donor_responses
        ADD COLUMN status text NOT NULL DEFAULT 'pending';
    END IF;
END $$;

-- Enable RLS
ALTER TABLE donor_responses ENABLE ROW LEVEL SECURITY;

-- Drop existing policies
DO $$ 
BEGIN
    DROP POLICY IF EXISTS "Users can view donor responses" ON donor_responses;
    DROP POLICY IF EXISTS "Users can create donor responses" ON donor_responses;
    DROP POLICY IF EXISTS "Users can update their own donor responses" ON donor_responses;
EXCEPTION
    WHEN undefined_table THEN 
        NULL;
END $$;

-- Policies for donor_responses
CREATE POLICY "Users can view donor responses"
    ON donor_responses
    FOR SELECT
    TO authenticated
    USING (true);

CREATE POLICY "Users can create donor responses"
    ON donor_responses
    FOR INSERT
    TO authenticated
    WITH CHECK (
        EXISTS (
            SELECT 1 FROM donors
            WHERE donors.id = donor_responses.donor_id
            AND donors.user_id = auth.uid()
        )
    );

CREATE POLICY "Users can update their own donor responses"
    ON donor_responses
    FOR UPDATE
    TO authenticated
    USING (
        EXISTS (
            SELECT 1 FROM donors
            WHERE donors.id = donor_responses.donor_id
            AND donors.user_id = auth.uid()
        )
    );

-- Add trigger for updated_at
CREATE OR REPLACE FUNCTION update_updated_at_column()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at = CURRENT_TIMESTAMP;
    RETURN NEW;
END;
$$ language 'plpgsql';

DROP TRIGGER IF EXISTS update_donor_responses_updated_at ON donor_responses;
CREATE TRIGGER update_donor_responses_updated_at
    BEFORE UPDATE ON donor_responses
    FOR EACH ROW
    EXECUTE FUNCTION update_updated_at_column();

-- Add indexes
DROP INDEX IF EXISTS idx_donor_responses_request;
DROP INDEX IF EXISTS idx_donor_responses_donor;
DROP INDEX IF EXISTS idx_donor_responses_status;
CREATE INDEX idx_donor_responses_request ON donor_responses(request_id);
CREATE INDEX idx_donor_responses_donor ON donor_responses(donor_id);

-- Add status index only if the column exists
DO $$
BEGIN
    IF EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_name = 'donor_responses' 
        AND column_name = 'status'
    ) THEN
        EXECUTE 'CREATE INDEX idx_donor_responses_status ON donor_responses(status)';
    END IF;
END $$;