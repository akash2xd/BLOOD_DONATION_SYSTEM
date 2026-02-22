-- Fix Row Level Security policies for emergency_requests table

-- Drop existing policies to start fresh
DROP POLICY IF EXISTS "Users can insert their own emergency requests" ON emergency_requests;
DROP POLICY IF EXISTS "Only authenticated users can insert emergency requests" ON emergency_requests;

-- Create the correct insert policy
CREATE POLICY "Anyone authenticated can insert emergency requests"
    ON emergency_requests 
    FOR INSERT
    TO authenticated
    WITH CHECK (true);

-- Additional policy that ensures user_id field matches auth.uid()
-- This is important for ownership of the request
CREATE POLICY "Users can only set their own user_id"
    ON emergency_requests 
    FOR INSERT
    TO authenticated
    WITH CHECK (user_id = auth.uid());

-- Ensure the table is in the realtime publication
ALTER PUBLICATION supabase_realtime ADD TABLE emergency_requests;

-- Make sure the correct indexes exist
CREATE INDEX IF NOT EXISTS idx_emergency_requests_user_id ON emergency_requests(user_id);
CREATE INDEX IF NOT EXISTS idx_emergency_requests_blood_type ON emergency_requests(blood_type);
CREATE INDEX IF NOT EXISTS idx_emergency_requests_status ON emergency_requests(status);

-- Set default values for required fields to avoid nulls
ALTER TABLE emergency_requests 
ALTER COLUMN status SET DEFAULT 'pending';

-- Optional: Update any NULL user_id values with the one from auth.users
UPDATE emergency_requests
SET user_id = auth.uid()
WHERE user_id IS NULL AND EXISTS (SELECT 1 FROM auth.users WHERE id = auth.uid()); 