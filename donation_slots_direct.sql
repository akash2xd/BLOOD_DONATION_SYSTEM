-- Donation Slots direct SQL script
-- Execute this in the Supabase SQL Editor

-- Add day_of_week column if it doesn't exist
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT FROM information_schema.columns 
    WHERE table_schema = 'public' 
    AND table_name = 'hospital_donation_slots' 
    AND column_name = 'day_of_week'
  ) THEN
    ALTER TABLE public.hospital_donation_slots 
    ADD COLUMN day_of_week TEXT CHECK (day_of_week IN ('Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'));
  END IF;
END
$$;

-- Make date column nullable to support recurring weekly slots
ALTER TABLE public.hospital_donation_slots 
ALTER COLUMN date DROP NOT NULL;

-- Add a constraint to ensure either date or day_of_week is provided
ALTER TABLE public.hospital_donation_slots 
DROP CONSTRAINT IF EXISTS check_date_or_day_of_week;

ALTER TABLE public.hospital_donation_slots 
ADD CONSTRAINT check_date_or_day_of_week 
CHECK (
  (date IS NOT NULL AND day_of_week IS NULL) OR 
  (date IS NULL AND day_of_week IS NOT NULL)
);

-- Create an index on day_of_week for efficient queries
CREATE INDEX IF NOT EXISTS idx_hospital_donation_slots_day_of_week 
ON public.hospital_donation_slots(day_of_week);

-- Add is_recurring column to distinguish between one-time and recurring slots
ALTER TABLE public.hospital_donation_slots 
ADD COLUMN IF NOT EXISTS is_recurring BOOLEAN DEFAULT false;

-- Create table if it doesn't exist (in case the original migration wasn't applied)
CREATE TABLE IF NOT EXISTS public.hospital_donation_slots (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  hospital_id UUID REFERENCES hospitals(id) ON DELETE CASCADE NOT NULL,
  date DATE,
  day_of_week TEXT CHECK (day_of_week IN ('Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday')),
  start_time TIME NOT NULL,
  end_time TIME NOT NULL,
  capacity INTEGER NOT NULL,
  booked_count INTEGER DEFAULT 0,
  is_recurring BOOLEAN DEFAULT false,
  created_at TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL,
  updated_at TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL,
  CONSTRAINT check_date_or_day_of_week CHECK (
    (date IS NOT NULL AND day_of_week IS NULL) OR 
    (date IS NULL AND day_of_week IS NOT NULL)
  )
);

-- Set up Row Level Security
ALTER TABLE public.hospital_donation_slots ENABLE ROW LEVEL SECURITY;

-- Create RLS policies if they don't exist
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT FROM pg_policies WHERE tablename = 'hospital_donation_slots' AND policyname = 'Hospitals can manage their donation slots'
  ) THEN
    CREATE POLICY "Hospitals can manage their donation slots" ON hospital_donation_slots
    FOR ALL TO authenticated
    USING (
      EXISTS (
        SELECT 1 FROM hospitals
        WHERE hospitals.id = hospital_id
        AND hospitals.user_id = auth.uid()
      )
    )
    WITH CHECK (
      EXISTS (
        SELECT 1 FROM hospitals
        WHERE hospitals.id = hospital_id
        AND hospitals.user_id = auth.uid()
      )
    );
  END IF;
END
$$;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT FROM pg_policies WHERE tablename = 'hospital_donation_slots' AND policyname = 'Anyone can view donation slots'
  ) THEN
    CREATE POLICY "Anyone can view donation slots" ON hospital_donation_slots
    FOR SELECT TO authenticated USING (true);
  END IF;
END
$$;

-- Add to realtime publication
BEGIN;
  -- Drop the publication if it exists
  DROP PUBLICATION IF EXISTS supabase_realtime;
  
  -- Recreate the publication with all necessary tables
  CREATE PUBLICATION supabase_realtime FOR TABLE
    blood_donations,
    blood_requests,
    donors,
    emergency_requests,
    hospital_donation_slots,
    hospital_donations,
    hospitals,
    user_profiles;
COMMIT;

-- Update the comment for the table
COMMENT ON TABLE hospital_donation_slots IS 'Available time slots for blood donation at hospitals, can be date-specific or recurring weekly slots'; 