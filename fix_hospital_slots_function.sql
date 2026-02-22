-- Fix the find_hospitals_with_slots function to correct type issues
-- The issue is that the function result type expects 'phone' to be TEXT
-- but the hospitals table has phone as VARCHAR(20)

-- Drop the existing function
DROP FUNCTION IF EXISTS find_hospitals_with_slots;

-- Recreate the function with corrected type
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
    phone TEXT,  -- Changed from VARCHAR(20) to TEXT to match return type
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
    -- Get the day of week for the provided date as text ('Monday', 'Tuesday', etc.)
    SELECT TO_CHAR(p_date, 'Day') INTO v_day_of_week;
    v_day_of_week := TRIM(v_day_of_week);
    
    RETURN QUERY
    SELECT 
        h.id as hospital_id,
        h.name,
        h.address,
        h.phone::TEXT,  -- Cast varchar to text explicitly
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
            AND hds.day_of_week = v_day_of_week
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
                AND hds2.day_of_week = v_day_of_week)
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

-- Fix get_hospital_available_slots function if it has similar issues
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
    -- Get the day of week for the provided date as text ('Monday', 'Tuesday', etc.)
    SELECT TO_CHAR(p_date, 'Day') INTO v_day_of_week;
    v_day_of_week := TRIM(v_day_of_week);
    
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
        AND hds.day_of_week = v_day_of_week
    ORDER BY
        hds.start_time;
END;
$$; 