-- HOSPITAL DONATIONS RLS FIX FOR 403 ERROR - FINAL VERSION
-- Copy and run this entire script in Supabase SQL Editor

-- Step 1: Drop existing RLS policies on hospital_donations to avoid conflicts
DROP POLICY IF EXISTS "Users can view their own donations" ON "hospital_donations";
DROP POLICY IF EXISTS "Hospitals can manage donations at their facility" ON "hospital_donations";
DROP POLICY IF EXISTS "Enable read access for authenticated users" ON "hospital_donations";
DROP POLICY IF EXISTS "Enable insert for authenticated users" ON "hospital_donations";
DROP POLICY IF EXISTS "Enable all for users based on donor_id" ON "hospital_donations";

-- Step 2: Create improved RLS policies

-- This is the critical policy that allows users to schedule donations
CREATE POLICY "Enable insert for authenticated users" 
ON "hospital_donations" FOR INSERT 
WITH CHECK (auth.role() = 'authenticated');

-- Allow users to view donations where they are the donor
CREATE POLICY "Users can view their own donations" 
ON "hospital_donations" FOR SELECT 
USING (
  EXISTS (
    SELECT 1 FROM "donors" d
    WHERE d.id = "hospital_donations".donor_id
    AND d.user_id = auth.uid()
  ) OR auth.role() = 'service_role'
);

-- Allow hospitals to manage donations at their facilities
-- FIXED: Use user_id instead of profile_id (hospitals connect directly to auth.users)
CREATE POLICY "Hospitals can manage donations at their facility" 
ON "hospital_donations" FOR ALL
USING (
  hospital_id IN (
    SELECT h.id FROM hospitals h
    WHERE h.user_id = auth.uid()
  ) OR auth.role() = 'service_role'
);

-- Step 3: Ensure RLS is enabled
ALTER TABLE "hospital_donations" ENABLE ROW LEVEL SECURITY;

-- Step 4: Add to realtime publication (fixed syntax)
DO $$
BEGIN
  -- Check if publication exists and table is not yet included
  IF EXISTS (
    SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime'
  ) AND NOT EXISTS (
    SELECT 1 FROM pg_publication_tables 
    WHERE pubname = 'supabase_realtime' 
    AND schemaname = 'public' 
    AND tablename = 'hospital_donations'
  ) THEN
    -- Execute dynamic SQL to add the table
    EXECUTE 'ALTER PUBLICATION supabase_realtime ADD TABLE public.hospital_donations';
  END IF;
END;
$$;

-- Step 5: Set default status if needed
ALTER TABLE hospital_donations 
ALTER COLUMN status SET DEFAULT 'scheduled';

-- Step 6: Verify the policies were created
SELECT 
  schemaname, 
  tablename, 
  policyname, 
  permissive, 
  cmd 
FROM 
  pg_policies 
WHERE 
  tablename = 'hospital_donations';

-- Step 7: Show any existing rows for context
SELECT * FROM hospital_donations LIMIT 10; 