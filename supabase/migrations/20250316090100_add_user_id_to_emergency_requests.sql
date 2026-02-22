-- Add user_id to emergency_requests
ALTER TABLE emergency_requests ADD COLUMN IF NOT EXISTS user_id UUID REFERENCES auth.users(id);

-- Update RLS policies
DO $$
BEGIN
    -- Drop existing policy if it exists
    DROP POLICY IF EXISTS "Users can update their own emergency requests" ON emergency_requests;
    
    -- Create new policy
    IF NOT EXISTS (
        SELECT 1 FROM pg_policies 
        WHERE tablename = 'emergency_requests' 
        AND policyname = 'Users can update their own emergency requests'
    ) THEN
        CREATE POLICY "Users can update their own emergency requests"
          ON emergency_requests
          FOR UPDATE
          TO authenticated
          USING (auth.uid() = user_id);
    END IF;
END $$;

-- Add index for user_id
CREATE INDEX IF NOT EXISTS idx_emergency_requests_user_id ON emergency_requests(user_id);