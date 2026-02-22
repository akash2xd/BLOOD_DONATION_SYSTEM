-- FIX HOSPITAL DONATIONS RLS POLICY VIOLATION
-- This fixes the 403 Forbidden error when scheduling donations

-- First check if the table exists
DO $$
BEGIN
  IF EXISTS (SELECT FROM pg_tables WHERE schemaname = 'public' AND tablename = 'hospital_donations') THEN
    -- Drop existing RLS policies on hospital_donations
    DROP POLICY IF EXISTS "Enable read access for authenticated users" ON "hospital_donations";
    DROP POLICY IF EXISTS "Enable insert for authenticated users" ON "hospital_donations";
    DROP POLICY IF EXISTS "Enable all for users based on donor_id" ON "hospital_donations";
    
    -- Create a more permissive policy for authenticated users
    CREATE POLICY "Enable read access for all authenticated users" 
    ON "hospital_donations" FOR SELECT 
    USING (auth.role() = 'authenticated');
    
    -- Allow authenticated users to insert donations
    CREATE POLICY "Enable insert for authenticated users" 
    ON "hospital_donations" FOR INSERT 
    WITH CHECK (auth.role() = 'authenticated');
    
    -- Make sure RLS is enabled for the table
    ALTER TABLE "hospital_donations" ENABLE ROW LEVEL SECURITY;
    
    -- Ensure the hospital_donations table is part of realtime subscription
    BEGIN;
      -- Check if the publication exists
      IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') THEN
        -- Add the table to the publication if it's not already included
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
    
    -- Verify all required columns exist
    DO $$
    BEGIN
      -- Add donor_id column if missing
      IF NOT EXISTS (SELECT 1 FROM information_schema.columns 
                     WHERE table_schema = 'public' AND table_name = 'hospital_donations' 
                     AND column_name = 'donor_id') THEN
        ALTER TABLE "hospital_donations" ADD COLUMN "donor_id" UUID REFERENCES "donors"("id");
      END IF;
      
      -- Add hospital_id column if missing
      IF NOT EXISTS (SELECT 1 FROM information_schema.columns 
                     WHERE table_schema = 'public' AND table_name = 'hospital_donations' 
                     AND column_name = 'hospital_id') THEN
        ALTER TABLE "hospital_donations" ADD COLUMN "hospital_id" UUID REFERENCES "hospitals"("id");
      END IF;
      
      -- Add slot_id column if missing
      IF NOT EXISTS (SELECT 1 FROM information_schema.columns 
                     WHERE table_schema = 'public' AND table_name = 'hospital_donations' 
                     AND column_name = 'slot_id') THEN
        ALTER TABLE "hospital_donations" ADD COLUMN "slot_id" UUID REFERENCES "hospital_donation_slots"("id");
      END IF;
      
      -- Add donation_date column if missing
      IF NOT EXISTS (SELECT 1 FROM information_schema.columns 
                     WHERE table_schema = 'public' AND table_name = 'hospital_donations' 
                     AND column_name = 'donation_date') THEN
        ALTER TABLE "hospital_donations" ADD COLUMN "donation_date" TIMESTAMP WITH TIME ZONE;
      END IF;
      
      -- Add status column if missing
      IF NOT EXISTS (SELECT 1 FROM information_schema.columns 
                     WHERE table_schema = 'public' AND table_name = 'hospital_donations' 
                     AND column_name = 'status') THEN
        ALTER TABLE "hospital_donations" ADD COLUMN "status" TEXT DEFAULT 'scheduled';
      END IF;
      
      -- Add notes column if missing
      IF NOT EXISTS (SELECT 1 FROM information_schema.columns 
                     WHERE table_schema = 'public' AND table_name = 'hospital_donations' 
                     AND column_name = 'notes') THEN
        ALTER TABLE "hospital_donations" ADD COLUMN "notes" TEXT;
      END IF;
    END;
    $$;
    
    -- Check existing data in the table
    SELECT * FROM hospital_donations LIMIT 10;
  ELSE
    RAISE NOTICE 'Table hospital_donations does not exist';
  END IF;
END;
$$; 