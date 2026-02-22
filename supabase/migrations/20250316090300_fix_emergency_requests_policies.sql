-- Drop all existing policies on emergency_requests
DO $$ 
BEGIN
    DROP POLICY IF EXISTS "Anyone can view emergency requests" ON emergency_requests;
    DROP POLICY IF EXISTS "Users can view their own emergency requests" ON emergency_requests;
    DROP POLICY IF EXISTS "Users can update their own emergency requests" ON emergency_requests;
EXCEPTION
    WHEN undefined_table THEN 
        NULL;
END $$;

-- Create new policies for emergency_requests
CREATE POLICY "Anyone can view emergency requests"
    ON emergency_requests
    FOR SELECT
    TO authenticated
    USING (true);

CREATE POLICY "Users can view their own emergency requests"
    ON emergency_requests
    FOR SELECT
    TO authenticated
    USING (auth.uid() = user_id);

CREATE POLICY "Users can update their own emergency requests"
    ON emergency_requests
    FOR UPDATE
    TO authenticated
    USING (auth.uid() = user_id);

-- Add missing indexes
DROP INDEX IF EXISTS idx_emergency_requests_user_id;
DROP INDEX IF EXISTS idx_emergency_requests_status;
CREATE INDEX idx_emergency_requests_user_id ON emergency_requests(user_id);
CREATE INDEX idx_emergency_requests_status ON emergency_requests(status);