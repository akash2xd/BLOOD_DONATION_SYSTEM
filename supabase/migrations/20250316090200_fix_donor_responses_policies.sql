-- Drop all existing policies on donor_responses
DO $$ 
BEGIN
    DROP POLICY IF EXISTS "Donors can manage their responses" ON donor_responses;
    DROP POLICY IF EXISTS "Anyone can insert donor responses" ON donor_responses;
    DROP POLICY IF EXISTS "Users can view their own donor responses" ON donor_responses;
    DROP POLICY IF EXISTS "Users can update their own donor responses" ON donor_responses;
    DROP POLICY IF EXISTS "Users can delete their own donor responses" ON donor_responses;
EXCEPTION
    WHEN undefined_table THEN 
        NULL;
END $$;

-- Create new policies for donor_responses
CREATE POLICY "Anyone can insert donor responses"
    ON donor_responses
    FOR INSERT
    TO authenticated
    WITH CHECK (true);

CREATE POLICY "Users can view their own donor responses"
    ON donor_responses
    FOR SELECT
    TO authenticated
    USING (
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

CREATE POLICY "Users can delete their own donor responses"
    ON donor_responses
    FOR DELETE
    TO authenticated
    USING (
        EXISTS (
            SELECT 1 FROM donors
            WHERE donors.id = donor_responses.donor_id
            AND donors.user_id = auth.uid()
        )
    );

-- Add missing indexes
DROP INDEX IF EXISTS idx_donor_responses_request;
DROP INDEX IF EXISTS idx_donor_responses_donor;
CREATE INDEX idx_donor_responses_request ON donor_responses(request_id);
CREATE INDEX idx_donor_responses_donor ON donor_responses(donor_id);