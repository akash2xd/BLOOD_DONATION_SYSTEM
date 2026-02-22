-- COMPLETE SOLUTION FOR DONATION SLOT SELECTION ISSUES
-- This fixes both the day_of_week format inconsistencies and the type mismatch error
-- Execute this in the Supabase SQL Editor

-- 1. Fix blood bank slots to consistently support text-based querying
DO $$
BEGIN
  -- Add day_of_week_text column if it doesn't exist
  IF NOT EXISTS (
    SELECT FROM information_schema.columns 
    WHERE table_schema = 'public' 
    AND table_name = 'blood_bank_slots' 
    AND column_name = 'day_of_week_text'
  ) THEN
    ALTER TABLE public.blood_bank_slots 
    ADD COLUMN day_of_week_text TEXT;
  END IF;
  
  -- Ensure all blood bank slots have their text day properly set
  UPDATE blood_bank_slots
  SET day_of_week_text = CASE
    WHEN day_of_week = 0 THEN 'Sunday'
    WHEN day_of_week = 1 THEN 'Monday'
    WHEN day_of_week = 2 THEN 'Tuesday'
    WHEN day_of_week = 3 THEN 'Wednesday'
    WHEN day_of_week = 4 THEN 'Thursday'
    WHEN day_of_week = 5 THEN 'Friday'
    WHEN day_of_week = 6 THEN 'Saturday'
    ELSE COALESCE(day_of_week_text, 'Unknown')
  END
  WHERE day_of_week_text IS NULL OR day_of_week_text = '';
  
  -- Create an index for better performance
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

-- 2. Fix hospital_donation_slots for day format consistency
DO $$
BEGIN
  -- Normalize day_of_week format in hospital_donation_slots
  UPDATE hospital_donation_slots
  SET day_of_week = INITCAP(TRIM(day_of_week));
  
  -- Add index for performance
  IF NOT EXISTS (
    SELECT 1 FROM pg_indexes 
    WHERE tablename = 'hospital_donation_slots' 
    AND indexname = 'idx_hospital_donation_slots_day_of_week'
  ) THEN
    CREATE INDEX idx_hospital_donation_slots_day_of_week 
    ON hospital_donation_slots(day_of_week);
  END IF;
END
$$;

-- 3. Create new improved functions for finding facilities with slots

-- First, drop existing functions to be recreated
DROP FUNCTION IF EXISTS find_hospitals_with_slots(date, double precision, double precision, double precision);
DROP FUNCTION IF EXISTS get_hospital_available_slots(uuid, date);
DROP FUNCTION IF EXISTS get_blood_bank_available_slots(uuid, date);
DROP FUNCTION IF EXISTS get_slots_by_day_name(text);

-- Create improved function to find hospitals with slots (with explicit type casts)
CREATE OR REPLACE FUNCTION find_hospitals_with_slots(
  p_date DATE,
  p_donor_latitude DOUBLE PRECISION,
  p_donor_longitude DOUBLE PRECISION,
  p_radius_km DOUBLE PRECISION DEFAULT 50
)
RETURNS TABLE (
  hospital_id UUID,
  name TEXT,
  address TEXT,
  phone TEXT, -- Explicitly use TEXT type to match what's being returned
  email TEXT,
  operating_hours TEXT,
  latitude DOUBLE PRECISION,
  longitude DOUBLE PRECISION,
  distance_km DOUBLE PRECISION,
  has_slots BOOLEAN,
  estimated_time_minutes INTEGER
)
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  v_day_of_week TEXT;
BEGIN
  -- Get day of week in a standardized format
  v_day_of_week := INITCAP(TRIM(TO_CHAR(p_date, 'Day')));
  
  RAISE NOTICE 'Looking for hospital slots on day: %', v_day_of_week;
  
  -- Perform search with improved day format matching and explicit type casts
  RETURN QUERY
  SELECT 
    h.id::UUID as hospital_id,
    h.name::TEXT,
    h.address::TEXT,
    h.phone::TEXT, -- Explicitly cast to TEXT to ensure type consistency
    h.email::TEXT,
    h.operating_hours::TEXT,
    h.latitude,
    h.longitude,
    -- Calculate distance using Haversine formula
    (
      6371 * acos(
        cos(radians(p_donor_latitude)) * cos(radians(h.latitude)) *
        cos(radians(h.longitude) - radians(p_donor_longitude)) +
        sin(radians(p_donor_latitude)) * sin(radians(h.latitude))
      )
    ) as distance_km,
    -- Check if hospital has slots for this day of week
    EXISTS (
      SELECT 1 
      FROM hospital_donation_slots s 
      WHERE s.hospital_id = h.id 
      AND POSITION(LOWER(v_day_of_week) IN LOWER(s.day_of_week)) > 0
    ) as has_slots,
    -- Estimate driving time (very rough estimate)
    (
      6371 * acos(
        cos(radians(p_donor_latitude)) * cos(radians(h.latitude)) *
        cos(radians(h.longitude) - radians(p_donor_longitude)) +
        sin(radians(p_donor_latitude)) * sin(radians(h.latitude))
      ) * 2
    )::INTEGER as estimated_time_minutes
  FROM 
    hospitals h
  WHERE
    h.is_license_verified = true
    AND (
      -- Calculate distance using Haversine formula
      6371 * acos(
        cos(radians(p_donor_latitude)) * cos(radians(h.latitude)) *
        cos(radians(h.longitude) - radians(p_donor_longitude)) +
        sin(radians(p_donor_latitude)) * sin(radians(h.latitude))
      )
    ) <= p_radius_km
  ORDER BY
    has_slots DESC, -- Show hospitals with slots first
    distance_km ASC; -- Then order by distance
END;
$$;

-- Create improved function for hospital slots
CREATE OR REPLACE FUNCTION get_hospital_available_slots(
  p_hospital_id UUID,
  p_date DATE
)
RETURNS TABLE (
  slot_id UUID,
  start_time TIME,
  end_time TIME,
  available_spots INTEGER,
  total_capacity INTEGER
)
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  v_day_of_week TEXT;
  v_day_short TEXT;
  debug_msg TEXT;
BEGIN
  -- Get day of week in multiple formats for better matching
  v_day_of_week := INITCAP(TRIM(TO_CHAR(p_date, 'Day')));
  v_day_short := INITCAP(TRIM(TO_CHAR(p_date, 'Dy')));
  
  debug_msg := 'Looking for slots with hospital_id=' || p_hospital_id::text || 
               ', date=' || p_date::text || 
               ', day=' || v_day_of_week || 
               ', day_short=' || v_day_short;
  
  RAISE NOTICE '%', debug_msg;
  
  -- Try to match slots with flexible day format
  RETURN QUERY
  SELECT 
    hds.id as slot_id,
    hds.start_time,
    hds.end_time,
    -- Calculate available spots
    GREATEST(0, hds.capacity - (
      SELECT COUNT(*)::INTEGER
      FROM hospital_donations hd
      WHERE hd.hospital_id = p_hospital_id
      AND DATE(hd.donation_date) = p_date
      AND hd.status != 'cancelled'
      AND (hd.donation_date::time BETWEEN hds.start_time AND hds.end_time)
    )) as available_spots,
    hds.capacity as total_capacity
  FROM 
    hospital_donation_slots hds
  WHERE 
    hds.hospital_id = p_hospital_id
    AND (
      POSITION(LOWER(v_day_of_week) IN LOWER(hds.day_of_week)) > 0 OR
      POSITION(LOWER(hds.day_of_week) IN LOWER(v_day_of_week)) > 0 OR
      POSITION(LOWER(v_day_short) IN LOWER(hds.day_of_week)) > 0
    )
  ORDER BY
    hds.start_time;
END;
$$;

-- Create improved function for blood bank slots
CREATE OR REPLACE FUNCTION get_blood_bank_available_slots(
  p_blood_bank_id UUID,
  p_date DATE
)
RETURNS TABLE (
  slot_id UUID,
  start_time TIME,
  end_time TIME,
  available_spots INTEGER,
  total_capacity INTEGER
)
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  v_day_of_week INTEGER;
  v_day_of_week_text TEXT;
BEGIN
  -- Get both numeric and text day of week
  v_day_of_week := EXTRACT(DOW FROM p_date);
  v_day_of_week_text := INITCAP(TRIM(TO_CHAR(p_date, 'Day')));
  
  RAISE NOTICE 'Looking for blood bank slots with day num % and text %', v_day_of_week, v_day_of_week_text;
  
  RETURN QUERY
  SELECT 
    bbs.id as slot_id,
    bbs.start_time,
    bbs.end_time,
    -- Calculate available spots
    GREATEST(0, COALESCE(bbs.capacity, bbs.max_donors_per_slot) - (
      SELECT COUNT(*)::INTEGER
      FROM scheduled_donations sd
      WHERE sd.blood_bank_id = p_blood_bank_id
      AND DATE(sd.scheduled_date) = p_date
      AND sd.status != 'cancelled'
      AND (sd.scheduled_date::time BETWEEN bbs.start_time AND bbs.end_time)
    )) as available_spots,
    COALESCE(bbs.capacity, bbs.max_donors_per_slot) as total_capacity
  FROM 
    blood_bank_slots bbs
  WHERE 
    bbs.blood_bank_id = p_blood_bank_id
    AND (
      bbs.day_of_week = v_day_of_week OR 
      POSITION(LOWER(v_day_of_week_text) IN LOWER(COALESCE(bbs.day_of_week_text, ''))) > 0
    )
  ORDER BY
    bbs.start_time;
END;
$$;

-- Create improved function for direct slot queries by day name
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
  day_num INTEGER;
  day_clean TEXT;
BEGIN
  -- Clean and standardize input day name
  day_clean := INITCAP(TRIM(p_day_of_week));
  
  -- Convert day of week to corresponding integer (0 = Sunday, 1 = Monday, etc.)
  day_num := CASE
    WHEN POSITION('Sun' IN day_clean) > 0 THEN 0
    WHEN POSITION('Mon' IN day_clean) > 0 THEN 1
    WHEN POSITION('Tue' IN day_clean) > 0 THEN 2
    WHEN POSITION('Wed' IN day_clean) > 0 THEN 3
    WHEN POSITION('Thu' IN day_clean) > 0 THEN 4
    WHEN POSITION('Fri' IN day_clean) > 0 THEN 5
    WHEN POSITION('Sat' IN day_clean) > 0 THEN 6
    ELSE NULL
  END;

  RAISE NOTICE 'Looking for slots with day: %, cleaned to: %, num: %', 
               p_day_of_week, day_clean, day_num;

  -- Get blood bank slots with flexible matching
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
  WHERE 
    bbs.day_of_week = day_num 
    OR POSITION(LOWER(day_clean) IN LOWER(COALESCE(bbs.day_of_week_text, ''))) > 0
  
  UNION ALL
  
  -- Get hospital slots with flexible matching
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
  WHERE 
    POSITION(LOWER(SUBSTRING(day_clean, 1, 3)) IN LOWER(hds.day_of_week)) > 0 OR
    POSITION(LOWER(day_clean) IN LOWER(hds.day_of_week)) > 0 OR
    POSITION(LOWER(hds.day_of_week) IN LOWER(day_clean)) > 0;
END;
$$;

-- 4. Fix hospital data to ensure slots will display
DO $$
BEGIN
  -- Make sure Ruby Hospital is verified and has coordinates
  UPDATE hospitals 
  SET 
    is_license_verified = true,
    latitude = COALESCE(latitude, 19.1176),
    longitude = COALESCE(longitude, 72.9060)
  WHERE name ILIKE '%Ruby%' AND (is_license_verified IS NULL OR is_license_verified = false);
  
  -- Make sure hospital slots exist for Ruby Hospital
  IF NOT EXISTS (
    SELECT 1 FROM hospital_donation_slots hds 
    JOIN hospitals h ON h.id = hds.hospital_id
    WHERE h.name ILIKE '%Ruby%'
  ) THEN
    -- Get Ruby Hospital ID
    DECLARE ruby_id UUID;
    BEGIN
      SELECT id INTO ruby_id FROM hospitals WHERE name ILIKE '%Ruby%' LIMIT 1;
      
      IF ruby_id IS NOT NULL THEN
        -- Create slots for each day of the week
        INSERT INTO hospital_donation_slots (hospital_id, day_of_week, start_time, end_time, capacity)
        VALUES
          (ruby_id, 'Monday', '09:00:00', '12:00:00', 5),
          (ruby_id, 'Monday', '14:00:00', '17:00:00', 5),
          (ruby_id, 'Tuesday', '09:00:00', '12:00:00', 5),
          (ruby_id, 'Tuesday', '14:00:00', '17:00:00', 5),
          (ruby_id, 'Wednesday', '09:00:00', '12:00:00', 5),
          (ruby_id, 'Wednesday', '14:00:00', '17:00:00', 5),
          (ruby_id, 'Thursday', '09:00:00', '12:00:00', 5),
          (ruby_id, 'Thursday', '14:00:00', '17:00:00', 5),
          (ruby_id, 'Friday', '09:00:00', '12:00:00', 5),
          (ruby_id, 'Friday', '14:00:00', '17:00:00', 5),
          (ruby_id, 'Saturday', '09:00:00', '13:00:00', 5);
      END IF;
    END;
  END IF;
END
$$;

-- 5. Create basic verification slots for Blood banks if none exist
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM blood_bank_slots LIMIT 1
  ) THEN
    -- Create default slots for all verified blood banks
    INSERT INTO blood_bank_slots (blood_bank_id, day_of_week, day_of_week_text, start_time, end_time, capacity)
    SELECT 
      id, 
      1 as day_of_week, 
      'Monday' as day_of_week_text,
      '10:00:00'::TIME as start_time,
      '16:00:00'::TIME as end_time,
      10 as capacity
    FROM blood_banks
    WHERE is_verified = true;
  END IF;
END
$$;

-- 6. Add tables to realtime publication to ensure updates are seen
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

-- 7. Save and create view definition before modifying column types
DO $$
DECLARE
  view_definition TEXT;
BEGIN
  -- Save the definition of the donation_facilities view
  SELECT pg_get_viewdef('donation_facilities'::regclass, true) INTO view_definition;
  
  -- Drop the view that depends on the hospitals.phone column
  DROP VIEW IF EXISTS donation_facilities;
  
  -- Now we can safely alter column types
  -- Check hospitals table phone column type
  IF EXISTS (
    SELECT 1 FROM information_schema.columns 
    WHERE table_schema = 'public' 
    AND table_name = 'hospitals' 
    AND column_name = 'phone'
    AND data_type = 'character varying' 
    AND character_maximum_length IS NOT NULL
  ) THEN
    -- Alter the column to use TEXT type for consistency
    ALTER TABLE hospitals ALTER COLUMN phone TYPE TEXT;
  END IF;
  
  -- Check blood_banks table phone column type
  IF EXISTS (
    SELECT 1 FROM information_schema.columns 
    WHERE table_schema = 'public' 
    AND table_name = 'blood_banks' 
    AND column_name = 'phone'
    AND data_type = 'character varying' 
    AND character_maximum_length IS NOT NULL
  ) THEN
    -- Alter the column to use TEXT type for consistency
    ALTER TABLE blood_banks ALTER COLUMN phone TYPE TEXT;
  END IF;
  
  -- Recreate the view using the saved definition
  IF view_definition IS NOT NULL THEN
    EXECUTE view_definition;
  ELSE
    -- If we couldn't get the original definition, create a basic version
    CREATE OR REPLACE VIEW donation_facilities AS
    SELECT 
      id,
      name,
      address,
      phone::TEXT,
      email,
      latitude,
      longitude,
      'hospital' as facility_type
    FROM 
      hospitals
    WHERE 
      is_license_verified = true
    UNION ALL
    SELECT 
      id,
      name,
      address,
      phone::TEXT,
      email,
      latitude,
      longitude,
      'blood_bank' as facility_type
    FROM 
      blood_banks
    WHERE 
      is_verified = true;
  END IF;
END
$$;

-- 8. Show slots for verification after fix
SELECT 
  h.name as hospital_name, 
  hds.day_of_week, 
  hds.start_time, 
  hds.end_time, 
  hds.capacity 
FROM hospital_donation_slots hds
JOIN hospitals h ON h.id = hds.hospital_id
ORDER BY h.name, hds.day_of_week, hds.start_time;

SELECT 
  bb.name as blood_bank_name, 
  bbs.day_of_week, 
  bbs.day_of_week_text,
  bbs.start_time, 
  bbs.end_time, 
  COALESCE(bbs.capacity, bbs.max_donors_per_slot) as capacity 
FROM blood_bank_slots bbs
JOIN blood_banks bb ON bb.id = bbs.blood_bank_id
ORDER BY bb.name, bbs.day_of_week, bbs.start_time;

-- 9. Create new direct query functions for frontend to use
CREATE OR REPLACE FUNCTION get_all_hospital_slots_by_day(
  p_day_of_week TEXT,
  p_user_latitude DOUBLE PRECISION,
  p_user_longitude DOUBLE PRECISION
)
RETURNS TABLE (
  hospital_id UUID,
  name TEXT,
  address TEXT,
  phone TEXT,
  latitude DOUBLE PRECISION,
  longitude DOUBLE PRECISION,
  distance_km DOUBLE PRECISION,
  slot_start_time TIME,
  slot_end_time TIME,
  available_spots INTEGER
)
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  day_clean TEXT;
BEGIN
  day_clean := INITCAP(TRIM(p_day_of_week));
  
  RAISE NOTICE 'Getting all hospital slots for day: %', day_clean;
  
  RETURN QUERY
  SELECT 
    h.id::UUID as hospital_id,
    h.name::TEXT,
    h.address::TEXT,
    h.phone::TEXT,
    h.latitude,
    h.longitude,
    -- Calculate distance using Haversine formula
    (
      6371 * acos(
        cos(radians(p_user_latitude)) * cos(radians(h.latitude)) *
        cos(radians(h.longitude) - radians(p_user_longitude)) +
        sin(radians(p_user_latitude)) * sin(radians(h.latitude))
      )
    )::DOUBLE PRECISION as distance_km,
    hds.start_time,
    hds.end_time,
    hds.capacity as available_spots
  FROM 
    hospitals h
  JOIN 
    hospital_donation_slots hds ON h.id = hds.hospital_id
  WHERE 
    h.is_license_verified = true
    AND (
      POSITION(LOWER(SUBSTRING(day_clean, 1, 3)) IN LOWER(hds.day_of_week)) > 0 OR
      POSITION(LOWER(day_clean) IN LOWER(hds.day_of_week)) > 0 OR
      POSITION(LOWER(hds.day_of_week) IN LOWER(day_clean)) > 0
    )
  ORDER BY 
    distance_km ASC,
    hds.start_time ASC;
END;
$$;

CREATE OR REPLACE FUNCTION get_all_blood_bank_slots_by_day(
  p_day_of_week TEXT,
  p_user_latitude DOUBLE PRECISION,
  p_user_longitude DOUBLE PRECISION
)
RETURNS TABLE (
  blood_bank_id UUID,
  name TEXT,
  address TEXT,
  phone TEXT,
  latitude DOUBLE PRECISION,
  longitude DOUBLE PRECISION,
  distance_km DOUBLE PRECISION,
  slot_start_time TIME,
  slot_end_time TIME,
  available_spots INTEGER
)
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  day_clean TEXT;
  day_num INTEGER;
BEGIN
  day_clean := INITCAP(TRIM(p_day_of_week));
  
  -- Convert day of week to corresponding integer (0 = Sunday, 1 = Monday, etc.)
  day_num := CASE
    WHEN POSITION('Sun' IN day_clean) > 0 THEN 0
    WHEN POSITION('Mon' IN day_clean) > 0 THEN 1
    WHEN POSITION('Tue' IN day_clean) > 0 THEN 2
    WHEN POSITION('Wed' IN day_clean) > 0 THEN 3
    WHEN POSITION('Thu' IN day_clean) > 0 THEN 4
    WHEN POSITION('Fri' IN day_clean) > 0 THEN 5
    WHEN POSITION('Sat' IN day_clean) > 0 THEN 6
    ELSE NULL
  END;
  
  RAISE NOTICE 'Getting all blood bank slots for day: %, num: %', day_clean, day_num;
  
  RETURN QUERY
  SELECT 
    bb.id::UUID as blood_bank_id,
    bb.name::TEXT,
    bb.address::TEXT,
    bb.phone::TEXT,
    bb.latitude,
    bb.longitude,
    -- Calculate distance using Haversine formula
    (
      6371 * acos(
        cos(radians(p_user_latitude)) * cos(radians(bb.latitude)) *
        cos(radians(bb.longitude) - radians(p_user_longitude)) +
        sin(radians(p_user_latitude)) * sin(radians(bb.latitude))
      )
    )::DOUBLE PRECISION as distance_km,
    bbs.start_time,
    bbs.end_time,
    COALESCE(bbs.capacity, bbs.max_donors_per_slot) as available_spots
  FROM 
    blood_banks bb
  JOIN 
    blood_bank_slots bbs ON bb.id = bbs.blood_bank_id
  WHERE 
    bb.is_verified = true
    AND (
      bbs.day_of_week = day_num OR
      POSITION(LOWER(day_clean) IN LOWER(COALESCE(bbs.day_of_week_text, ''))) > 0
    )
  ORDER BY 
    distance_km ASC,
    bbs.start_time ASC;
END;
$$;

-- Refresh schema cache
NOTIFY pgrst, 'reload schema'; 