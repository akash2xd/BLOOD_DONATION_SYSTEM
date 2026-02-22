-- Fix for type mismatch error in find_hospitals_with_slots function
-- This addresses the PostgreSQL error 42804: Returned type character varying(20) does not match expected type text

-- Drop and recreate the function with consistent types
DROP FUNCTION IF EXISTS find_hospitals_with_slots(date, double precision, double precision, double precision);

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
  
  -- Perform search with improved day format matching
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

-- Update the database schema cache to reflect changes
NOTIFY pgrst, 'reload schema'; 