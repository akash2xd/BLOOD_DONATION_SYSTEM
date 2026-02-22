-- Fix for hospital_donations RLS policy
-- This solves the 403 Forbidden error when scheduling donations

-- Check the original hospital_donations table creation and existing policies
DO $$
DECLARE
  policy_count int;
BEGIN
  -- Check how many policies exist
  SELECT COUNT(*) INTO policy_count
  FROM pg_policies
  WHERE tablename = 'hospital_donations';
  
  RAISE NOTICE 'Found % policies on hospital_donations table', policy_count;
END;
$$;

-- Drop existing RLS policies on hospital_donations
DROP POLICY IF EXISTS "Users can view their own donations" ON "hospital_donations";
DROP POLICY IF EXISTS "Hospitals can manage donations at their facility" ON "hospital_donations";
DROP POLICY IF EXISTS "Enable read access for authenticated users" ON "hospital_donations";
DROP POLICY IF EXISTS "Enable insert for authenticated users" ON "hospital_donations";
DROP POLICY IF EXISTS "Enable all for users based on donor_id" ON "hospital_donations";

-- Create new RLS policies
-- 1. Allow any authenticated user to insert donations
CREATE POLICY "Enable insert for authenticated users" 
ON "hospital_donations" FOR INSERT 
WITH CHECK (auth.role() = 'authenticated');

-- 2. Allow users to view donations where they are the donor
CREATE POLICY "Users can view their own donations" 
ON "hospital_donations" FOR SELECT 
USING (
  EXISTS (
    SELECT 1 FROM "donors" d
    WHERE d.id = "hospital_donations".donor_id
    AND d.user_id = auth.uid()
  ) OR auth.role() = 'service_role'
);

-- 3. Allow hospitals to view/update donations for their facility
CREATE POLICY "Hospitals can manage donations at their facility" 
ON "hospital_donations" FOR ALL
USING (
  hospital_id IN (
    SELECT h.id FROM hospitals h
    JOIN profiles p ON p.id = h.profile_id
    WHERE p.user_id = auth.uid()
  ) OR auth.role() = 'service_role'
);

-- Ensure RLS is enabled
ALTER TABLE "hospital_donations" ENABLE ROW LEVEL SECURITY;

-- Make sure the hospital_donations table is in the real-time publication
BEGIN;
  IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') THEN
    IF NOT EXISTS (
      SELECT 1 FROM pg_publication_tables 
      WHERE pubname = 'supabase_realtime' 
      AND schemaname = 'public' 
      AND tablename = 'hospital_donations'
    ) THEN
      ALTER PUBLICATION supabase_realtime ADD TABLE public.hospital_donations;
    END IF;
  END IF;
COMMIT;

-- Verify that donation status can be updated
DO $$
BEGIN
  -- Ensure status column has default value
  IF EXISTS (
    SELECT 1 
    FROM information_schema.columns 
    WHERE table_schema = 'public' 
    AND table_name = 'hospital_donations' 
    AND column_name = 'status'
  ) THEN
    -- Add default value if not already there
    ALTER TABLE hospital_donations 
    ALTER COLUMN status SET DEFAULT 'scheduled';
  END IF;
END;
$$;

-- Debug log to confirm migration was applied
DO $$
BEGIN
  RAISE NOTICE 'Migration complete: Fixed hospital_donations RLS policies';
END;
$$; 