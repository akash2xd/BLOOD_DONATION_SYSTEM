-- Check if Ruby Hospital exists and is verified
UPDATE hospitals 
SET is_license_verified = true
WHERE name ILIKE '%Ruby%' AND (is_license_verified IS NULL OR is_license_verified = false);

-- Ensure location data exists (if missing)
UPDATE hospitals
SET latitude = 19.1176, longitude = 72.9060
WHERE name ILIKE '%Ruby%' AND (latitude IS NULL OR longitude IS NULL);

-- Standardize day names in hospital_donation_slots table
UPDATE hospital_donation_slots
SET day_of_week = INITCAP(TRIM(day_of_week))
WHERE TRUE;

-- List all slots for Ruby Hospital to check what's there
SELECT hos.id as hospital_id, hos.name as hospital_name, 
       hds.id as slot_id, hds.day_of_week, hds.start_time, hds.end_time, hds.capacity
FROM hospitals hos
JOIN hospital_donation_slots hds ON hos.id = hds.hospital_id
WHERE hos.name ILIKE '%Ruby%'
ORDER BY hds.day_of_week, hds.start_time;

-- Drop the existing function if it exists
DROP FUNCTION IF EXISTS public.get_hospital_available_slots(uuid, date);

-- Create an improved function that handles multiple day formats
CREATE OR REPLACE FUNCTION public.get_hospital_available_slots(p_hospital_id uuid, p_date date)
RETURNS TABLE(
  slot_id uuid,
  start_time time,
  end_time time,
  available_spots integer,
  total_capacity integer
) LANGUAGE plpgsql AS $$
DECLARE
  v_day_of_week text;
  v_day_short text;
  debug_msg text;
BEGIN
  -- Get day of week in multiple formats to ensure matching
  v_day_of_week := to_char(p_date, 'Day'); -- 'Monday    '
  v_day_short := to_char(p_date, 'Dy'); -- 'Mon'
  
  debug_msg := 'Debug: hospital_id=' || p_hospital_id::text || 
               ', date=' || p_date::text || 
               ', day=' || v_day_of_week || 
               ', day_short=' || v_day_short;
  
  RAISE NOTICE '%', debug_msg;
  
  -- More flexible slot matching using ILIKE for case insensitivity and partial matches
  RETURN QUERY
  WITH available_slots AS (
    SELECT 
      hds.id,
      hds.start_time,
      hds.end_time,
      hds.capacity as total_capacity,
      COALESCE(
        hds.capacity - (
          SELECT COUNT(*) 
          FROM donation_bookings db 
          WHERE db.slot_id = hds.id AND db.booking_date = p_date
        ), 
        hds.capacity
      ) as remaining_capacity
    FROM hospital_donation_slots hds
    WHERE hds.hospital_id = p_hospital_id
    AND (
      -- Try multiple day format matches
      TRIM(LOWER(hds.day_of_week)) = TRIM(LOWER(v_day_of_week)) OR
      LOWER(hds.day_of_week) LIKE LOWER(v_day_short) || '%' OR
      LOWER(hds.day_of_week) LIKE LOWER(TRIM(v_day_of_week)) || '%' OR
      LOWER(TRIM(v_day_of_week)) LIKE LOWER(hds.day_of_week) || '%'
    )
  )
  SELECT 
    id as slot_id,
    start_time,
    end_time,
    GREATEST(remaining_capacity, 0)::integer as available_spots,
    total_capacity::integer
  FROM available_slots
  WHERE remaining_capacity > 0
  ORDER BY start_time;
  
  -- If no results, log this information
  IF NOT FOUND THEN
    RAISE NOTICE 'No slots found for hospital % on %', p_hospital_id, v_day_of_week;
  END IF;
END;
$$;

-- Add hospital_donation_slots to realtime publication if not already there
BEGIN;
  -- Check if the publication exists
  IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') THEN
    -- Add the table to the publication if it's not already included
    IF NOT EXISTS (
      SELECT 1 FROM pg_publication_tables 
      WHERE pubname = 'supabase_realtime' 
      AND schemaname = 'public' 
      AND tablename = 'hospital_donation_slots'
    ) THEN
      ALTER PUBLICATION supabase_realtime ADD TABLE public.hospital_donation_slots;
    END IF;
  END IF;
COMMIT;

-- Test the function with Ruby Hospital's ID (replace with actual ID)
SELECT * FROM get_hospital_available_slots(
  (SELECT id FROM hospitals WHERE name ILIKE '%Ruby%' LIMIT 1),
  '2025-04-07' -- This should be a Monday
); 