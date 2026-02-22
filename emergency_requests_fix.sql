-- Add missing columns if needed
ALTER TABLE emergency_requests ADD COLUMN IF NOT EXISTS contact_number TEXT;
ALTER TABLE emergency_requests ADD COLUMN IF NOT EXISTS patient_name TEXT;
ALTER TABLE emergency_requests ADD COLUMN IF NOT EXISTS units_required INTEGER;
ALTER TABLE emergency_requests ADD COLUMN IF NOT EXISTS hospital_name TEXT;
ALTER TABLE emergency_requests ADD COLUMN IF NOT EXISTS hospital_address TEXT;
ALTER TABLE emergency_requests ADD COLUMN IF NOT EXISTS contact_person TEXT;
ALTER TABLE emergency_requests ADD COLUMN IF NOT EXISTS urgency_level TEXT DEFAULT 'urgent';
ALTER TABLE emergency_requests ADD COLUMN IF NOT EXISTS notes TEXT;

-- Set defaults for any NULL values in existing rows
UPDATE emergency_requests 
SET contact_number = 'Unknown' 
WHERE contact_number IS NULL;

-- Fix RLS policies
DROP POLICY IF EXISTS "Users can insert their own emergency requests" ON emergency_requests;
DROP POLICY IF EXISTS "Only authenticated users can insert emergency requests" ON emergency_requests;

-- Create proper insert policies
CREATE POLICY "Anyone authenticated can insert emergency requests"
    ON emergency_requests 
    FOR INSERT
    TO authenticated
    WITH CHECK (true);

-- Only allow users to insert rows where user_id matches their auth.uid()
CREATE POLICY "Users can only set their own user_id"
    ON emergency_requests 
    FOR INSERT
    TO authenticated
    WITH CHECK (user_id = auth.uid());

-- Add any missing select policies
DROP POLICY IF EXISTS "Anyone can view emergency requests" ON emergency_requests;
CREATE POLICY "Anyone can view emergency requests"
    ON emergency_requests
    FOR SELECT
    TO authenticated
    USING (true);

-- Make sure indexes exist
CREATE INDEX IF NOT EXISTS idx_emergency_requests_user_id ON emergency_requests(user_id);
CREATE INDEX IF NOT EXISTS idx_emergency_requests_blood_type ON emergency_requests(blood_type);
CREATE INDEX IF NOT EXISTS idx_emergency_requests_status ON emergency_requests(status);

-- Add to realtime
ALTER PUBLICATION supabase_realtime ADD TABLE emergency_requests;

-- Set default for status column
ALTER TABLE emergency_requests 
ALTER COLUMN status SET DEFAULT 'pending';

-- Uncomment if you have access to this function
-- SELECT pg_notify('pgrst', 'reload schema'); 