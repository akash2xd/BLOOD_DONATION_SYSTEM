-- Fix the get_slots_by_day_name function to properly handle the day_num variable
-- This fixes the error: "column "day_num" does not exist"

-- Create a corrected version of the function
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

-- Notify clients to reload the schema
NOTIFY pgrst, 'reload schema'; 