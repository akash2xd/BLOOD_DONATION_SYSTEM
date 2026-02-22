-- Modify hospital_donation_slots table to work with days of the week
-- First, create a new column for day of week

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

-- Update the publication to ensure real-time updates work
DROP PUBLICATION IF EXISTS supabase_realtime;
CREATE PUBLICATION supabase_realtime FOR TABLE
    blood_donations,
    blood_requests,
    donors,
    emergency_requests,
    hospital_donation_slots,
    hospital_donations,
    hospitals,
    user_profiles;

-- Update comment to reflect the changes
COMMENT ON TABLE hospital_donation_slots IS 'Available time slots for blood donation at hospitals, can be date-specific or recurring weekly slots'; 