-- Fix the relationship between hospital_donation_slots and hospitals
-- This script ensures that all slots have valid hospital references

-- First, check which slots have hospital data issues
SELECT 
  hds.id as slot_id,
  hds.hospital_id,
  hds.day_of_week,
  hds.start_time,
  hds.end_time,
  h.id as existing_hospital_id,
  h.name as hospital_name
FROM 
  hospital_donation_slots hds
LEFT JOIN 
  hospitals h ON hds.hospital_id = h.id
WHERE 
  h.id IS NULL;

-- Enable checking for problematic slots in RLS policies
DO $$
BEGIN
  -- Make sure we have the correct foreign key relationship
  IF NOT EXISTS (
    SELECT 1 FROM information_schema.table_constraints 
    WHERE constraint_name = 'hospital_donation_slots_hospital_id_fkey' 
    AND table_name = 'hospital_donation_slots'
  ) THEN
    -- Add the foreign key if it doesn't exist
    ALTER TABLE hospital_donation_slots 
    ADD CONSTRAINT hospital_donation_slots_hospital_id_fkey 
    FOREIGN KEY (hospital_id) REFERENCES hospitals(id) ON DELETE CASCADE;
  END IF;
  
  -- Check if any slots refer to non-existent hospitals
  IF EXISTS (
    SELECT 1 
    FROM hospital_donation_slots hds
    LEFT JOIN hospitals h ON hds.hospital_id = h.id
    WHERE h.id IS NULL
  ) THEN
    RAISE NOTICE 'Some hospital_donation_slots have invalid hospital_id references';
  END IF;

  -- Update RLS policies to ensure proper joins
  DROP POLICY IF EXISTS "Anyone can view donation slots" ON hospital_donation_slots;
  CREATE POLICY "Anyone can view donation slots"
    ON hospital_donation_slots
    FOR SELECT
    TO authenticated
    USING (
      EXISTS (
        SELECT 1 FROM hospitals h 
        WHERE hospital_id = h.id AND h.is_license_verified = true
      ) OR auth.uid() IN (
        SELECT user_id FROM hospitals WHERE id = hospital_id
      )
    );
END;
$$;

-- Ensure hospital slots are included in real-time updates
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE hospital_donation_slots;
  END IF;
END;
$$;

-- Create more efficient index for searching slots by day of week
CREATE INDEX IF NOT EXISTS idx_hospital_donation_slots_day_of_week 
ON hospital_donation_slots(day_of_week);

-- Create combined index for faster slot lookups
CREATE INDEX IF NOT EXISTS idx_hospital_donation_slots_hospital_day 
ON hospital_donation_slots(hospital_id, day_of_week); 