-- DIRECT SQL FIX FOR BLOOD BANK SLOTS DAY OF WEEK ISSUE
-- Execute this in the Supabase SQL Editor to instantly fix the issues

-- Fix 1: Add day_of_week_text column if it doesn't exist
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT FROM information_schema.columns 
    WHERE table_schema = 'public' 
    AND table_name = 'blood_bank_slots' 
    AND column_name = 'day_of_week_text'
  ) THEN
    ALTER TABLE public.blood_bank_slots 
    ADD COLUMN day_of_week_text TEXT;
    
    -- Update the day_of_week_text based on the numeric value
    UPDATE public.blood_bank_slots
    SET day_of_week_text = CASE
      WHEN day_of_week = 0 THEN 'Sunday'
      WHEN day_of_week = 1 THEN 'Monday'
      WHEN day_of_week = 2 THEN 'Tuesday'
      WHEN day_of_week = 3 THEN 'Wednesday'
      WHEN day_of_week = 4 THEN 'Thursday'
      WHEN day_of_week = 5 THEN 'Friday'
      WHEN day_of_week = 6 THEN 'Saturday'
    END;
  END IF;
END
$$;

-- Fix 2: Create index on day_of_week_text for better performance
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_indexes 
    WHERE tablename = 'blood_bank_slots' 
    AND indexname = 'idx_blood_bank_slots_day_of_week_text'
  ) THEN
    CREATE INDEX idx_blood_bank_slots_day_of_week_text 
    ON blood_bank_slots(day_of_week_text);
  END IF;
END
$$;

-- Fix 3: Create function to get slots by day name (bridge for text/integer day of week)
CREATE OR REPLACE FUNCTION get_slots_by_day_name(
  p_day_of_week TEXT
)
RETURNS TABLE (
  id UUID,
  blood_bank_id UUID,
  hospital_id UUID,
  day_of_week TEXT,
  start_time TIME,
  end_time TIME,
  capacity INTEGER,
  slot_type TEXT
)
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  -- Declare all variables at the top level
  day_num INTEGER;
BEGIN
  -- First, standardize the day name by trimming and ensuring proper format
  p_day_of_week := TRIM(p_day_of_week);
  
  -- Convert day of week to corresponding integer (0 = Sunday, 1 = Monday, etc.)
  day_num := CASE
    WHEN p_day_of_week = 'Sunday' THEN 0
    WHEN p_day_of_week = 'Monday' THEN 1
    WHEN p_day_of_week = 'Tuesday' THEN 2
    WHEN p_day_of_week = 'Wednesday' THEN 3
    WHEN p_day_of_week = 'Thursday' THEN 4
    WHEN p_day_of_week = 'Friday' THEN 5
    WHEN p_day_of_week = 'Saturday' THEN 6
    ELSE NULL
  END;

  -- Get blood bank slots, using both text and integer matching
  RETURN QUERY
  SELECT 
    bbs.id,
    bbs.blood_bank_id,
    NULL::UUID as hospital_id,
    COALESCE(bbs.day_of_week_text, 
      CASE 
        WHEN bbs.day_of_week = 0 THEN 'Sunday'
        WHEN bbs.day_of_week = 1 THEN 'Monday'
        WHEN bbs.day_of_week = 2 THEN 'Tuesday'
        WHEN bbs.day_of_week = 3 THEN 'Wednesday'
        WHEN bbs.day_of_week = 4 THEN 'Thursday'
        WHEN bbs.day_of_week = 5 THEN 'Friday'
        WHEN bbs.day_of_week = 6 THEN 'Saturday'
        ELSE 'Unknown'
      END) as day_of_week,
    bbs.start_time,
    bbs.end_time,
    COALESCE(bbs.capacity, bbs.max_donors_per_slot) as capacity,
    'blood_bank' as slot_type
  FROM blood_bank_slots bbs
  WHERE bbs.day_of_week = day_num OR bbs.day_of_week_text = p_day_of_week
  
  UNION ALL
  
  -- Get hospital slots
  SELECT 
    hds.id,
    NULL::UUID as blood_bank_id,
    hds.hospital_id,
    hds.day_of_week,
    hds.start_time,
    hds.end_time,
    hds.capacity,
    'hospital' as slot_type
  FROM hospital_donation_slots hds
  WHERE hds.day_of_week = p_day_of_week;
END;
$$;

-- Fix 4: Fix the issue with real-time updates publication
DO $$
DECLARE
  has_publication BOOLEAN;
BEGIN
  -- Check if the publication exists
  SELECT EXISTS (
    SELECT 1 FROM pg_publication 
    WHERE pubname = 'supabase_realtime'
  ) INTO has_publication;

  IF has_publication THEN
    -- Check if tables are already in the publication before adding them
    IF NOT EXISTS (
      SELECT 1 FROM pg_publication_tables 
      WHERE pubname = 'supabase_realtime' 
      AND tablename = 'hospital_donation_slots'
    ) THEN
      ALTER PUBLICATION supabase_realtime ADD TABLE hospital_donation_slots;
    END IF;
    
    IF NOT EXISTS (
      SELECT 1 FROM pg_publication_tables 
      WHERE pubname = 'supabase_realtime' 
      AND tablename = 'blood_bank_slots'
    ) THEN
      ALTER PUBLICATION supabase_realtime ADD TABLE blood_bank_slots;
    END IF;
  ELSE
    -- If no publication exists, create one with all necessary tables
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
  END IF;
END
$$;

-- Fix 5: Make sure the blood_bank_slots are included in RLS policies
DROP POLICY IF EXISTS "Anyone can view blood bank slots" ON public.blood_bank_slots;
CREATE POLICY "Anyone can view blood bank slots" 
ON public.blood_bank_slots
FOR SELECT 
TO authenticated 
USING (true);

-- Fix 6: Test query to verify the fix
SELECT * FROM get_slots_by_day_name('Monday') LIMIT 5;

-- Reload schema
NOTIFY pgrst, 'reload schema'; 