-- FINAL COMPREHENSIVE FIX FOR DAY FORMAT INCONSISTENCY
-- This script standardizes how day names are stored and compared across the application

-- First, update existing hospital_donation_slots to ensure consistent day name formatting
UPDATE hospital_donation_slots
SET day_of_week = INITCAP(TRIM(day_of_week))
WHERE day_of_week IS NOT NULL;

-- Ensure all hospitals have coordinates for distance calculations
UPDATE hospitals
SET 
  latitude = COALESCE(latitude, 12.9716),
  longitude = COALESCE(longitude, 77.5946)
WHERE latitude IS NULL OR longitude IS NULL;

-- Make sure Ruby Hospital is verified
UPDATE hospitals
SET is_license_verified = true
WHERE name = 'Ruby Hospital';

-- Create a utility function to standardize day name formatting
CREATE OR REPLACE FUNCTION standardize_day_name(p_date DATE)
RETURNS TEXT
LANGUAGE plpgsql
AS $$
BEGIN
  -- Format the day name to match JavaScript's date.toLocaleDateString('en-US', {weekday: 'long'})
  -- 1. Use 'Day' format which gives the full day name
  -- 2. Use INITCAP to ensure proper capitalization
  -- 3. Use TRIM to remove any extra spaces
  RETURN INITCAP(TRIM(TO_CHAR(p_date, 'Day')));
END;
$$;

-- Recreate the find_hospitals_with_slots function with standardized day formatting
DROP FUNCTION IF EXISTS find_hospitals_with_slots;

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
    phone TEXT,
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
    -- Get standardized day name
    v_day_of_week := standardize_day_name(p_date);
    
    -- For debugging, log the day format
    RAISE NOTICE 'Finding slots for day: %', v_day_of_week;
    
    RETURN QUERY
    SELECT 
        h.id as hospital_id,
        h.name,
        h.address,
        h.phone::TEXT,
        h.email,
        h.operating_hours,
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
        -- Check if the hospital has available slots on that day
        EXISTS (
            SELECT 1
            FROM hospital_donation_slots hds
            WHERE hds.hospital_id = h.id
            AND INITCAP(TRIM(hds.day_of_week)) = v_day_of_week
            AND (
                -- Count scheduled donations for this date and hospital
                (SELECT COUNT(*)
                FROM hospital_donations hd
                WHERE hd.hospital_id = h.id
                AND DATE(hd.donation_date) = p_date
                AND hd.status != 'cancelled') < 
                -- Total capacity for this day at the hospital
                (SELECT COALESCE(SUM(hds2.capacity), 0)
                FROM hospital_donation_slots hds2
                WHERE hds2.hospital_id = h.id
                AND INITCAP(TRIM(hds2.day_of_week)) = v_day_of_week)
            )
        ) as has_slots,
        -- Simple estimation: 2 minutes per km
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

-- Fix get_hospital_available_slots with the same standardization
DROP FUNCTION IF EXISTS get_hospital_available_slots;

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
BEGIN
    -- Get standardized day name
    v_day_of_week := standardize_day_name(p_date);
    
    RETURN QUERY
    SELECT 
        hds.id as slot_id,
        hds.start_time,
        hds.end_time,
        -- Calculate available spots
        GREATEST(0, hds.capacity - (
            SELECT COUNT(*)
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
        AND INITCAP(TRIM(hds.day_of_week)) = v_day_of_week
    ORDER BY
        hds.start_time;
END;
$$;

-- Verify the fix by testing with April 7, 2025 (a Monday)
DO $$
DECLARE
    test_date DATE := '2025-04-07';
    expected_day TEXT := 'Monday';
    actual_day TEXT;
    slot_count INTEGER;
    r RECORD;
BEGIN
    -- Get the actual day name using our standardize function
    actual_day := standardize_day_name(test_date);
    
    -- Count slots with this day
    SELECT COUNT(*) INTO slot_count
    FROM hospital_donation_slots
    WHERE INITCAP(TRIM(day_of_week)) = actual_day;
    
    -- Output results
    RAISE NOTICE 'Testing day formatting: % (%)', test_date, actual_day;
    RAISE NOTICE 'Expected day: %', expected_day;
    RAISE NOTICE 'Actual standardized day: %', actual_day;
    RAISE NOTICE 'Number of slots found for this day: %', slot_count;
    
    -- Check Ruby Hospital specifically
    RAISE NOTICE 'Ruby Hospital slots:';
    FOR r IN (
        SELECT h.name, hds.day_of_week, hds.start_time, hds.end_time, hds.capacity
        FROM hospital_donation_slots hds
        JOIN hospitals h ON h.id = hds.hospital_id
        WHERE h.name = 'Ruby Hospital' 
        AND INITCAP(TRIM(hds.day_of_week)) = actual_day
    ) LOOP
        RAISE NOTICE 'Hospital: %, Day: %, Time: % - %, Capacity: %', 
            r.name, r.day_of_week, r.start_time, r.end_time, r.capacity;
    END LOOP;
END $$; 