-- Fix syntax issues with publication management in previous migrations
-- This addresses the error: "syntax error at or near 'NOT'"

-- First check if real-time publication exists
DO $$
DECLARE
  has_publication BOOLEAN;
BEGIN
  SELECT EXISTS (
    SELECT 1 FROM pg_publication 
    WHERE pubname = 'supabase_realtime'
  ) INTO has_publication;
  
  -- If publication doesn't exist, create it with the necessary tables
  IF NOT has_publication THEN
    CREATE PUBLICATION supabase_realtime FOR TABLE
      blood_donations,
      blood_requests,
      donors,
      emergency_requests,
      hospital_donation_slots,
      hospital_donations,
      hospitals,
      user_profiles,
      blood_bank_slots,
      blood_banks;
  ELSE
    -- If publication exists, add tables if they're not already included
    -- For hospital_donation_slots
    IF NOT EXISTS (
      SELECT 1 FROM pg_publication_tables 
      WHERE pubname = 'supabase_realtime' 
      AND tablename = 'hospital_donation_slots'
    ) THEN
      ALTER PUBLICATION supabase_realtime ADD TABLE hospital_donation_slots;
    END IF;
    
    -- For blood_bank_slots
    IF NOT EXISTS (
      SELECT 1 FROM pg_publication_tables 
      WHERE pubname = 'supabase_realtime' 
      AND tablename = 'blood_bank_slots'
    ) THEN
      ALTER PUBLICATION supabase_realtime ADD TABLE blood_bank_slots;
    END IF;
  END IF;
END;
$$;

-- Refresh schema cache
NOTIFY pgrst, 'reload schema'; 