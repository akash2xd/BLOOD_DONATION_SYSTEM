-- Fix Schedule Donation Workflow
-- Execute this in the Supabase SQL Editor

-- Add city and state columns to blood_banks table if they don't exist
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT FROM information_schema.columns 
    WHERE table_schema = 'public' 
    AND table_name = 'blood_banks' 
    AND column_name = 'city'
  ) THEN
    ALTER TABLE public.blood_banks
    ADD COLUMN city TEXT;
  END IF;
  
  IF NOT EXISTS (
    SELECT FROM information_schema.columns 
    WHERE table_schema = 'public' 
    AND table_name = 'blood_banks' 
    AND column_name = 'state'
  ) THEN
    ALTER TABLE public.blood_banks
    ADD COLUMN state TEXT;
  END IF;
END
$$;

-- Set default values for existing records
UPDATE public.blood_banks
SET city = 'Unknown', state = 'Unknown'
WHERE city IS NULL OR state IS NULL;

-- Update blood_banks table to include user_id for authentication if missing
ALTER TABLE public.blood_banks
ADD COLUMN IF NOT EXISTS user_id UUID REFERENCES auth.users(id);

-- Create a function to find blood banks with available slots on a specific date
CREATE OR REPLACE FUNCTION find_blood_banks_with_slots(
    p_date DATE,
    p_donor_latitude DOUBLE PRECISION,
    p_donor_longitude DOUBLE PRECISION,
    p_radius_km DOUBLE PRECISION DEFAULT 50
)
RETURNS TABLE (
    bank_id UUID,
    name TEXT,
    address TEXT,
    city TEXT,
    state TEXT,
    phone TEXT,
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
    v_day_of_week INTEGER;
BEGIN
    -- Get the day of week for the provided date (0 = Sunday, 6 = Saturday)
    v_day_of_week := EXTRACT(DOW FROM p_date);
    
    RETURN QUERY
    SELECT 
        bb.id as bank_id,
        bb.name,
        bb.address,
        bb.city,
        bb.state,
        bb.phone,
        bb.operating_hours,
        bb.latitude,
        bb.longitude,
        -- Calculate distance using Haversine formula
        (
            6371 * acos(
                cos(radians(p_donor_latitude)) * cos(radians(bb.latitude)) *
                cos(radians(bb.longitude) - radians(p_donor_longitude)) +
                sin(radians(p_donor_latitude)) * sin(radians(bb.latitude))
            )
        ) as distance_km,
        -- Check if the blood bank has available slots on that day
        EXISTS (
            SELECT 1
            FROM blood_bank_slots bbs
            WHERE bbs.blood_bank_id = bb.id
            AND bbs.day_of_week = v_day_of_week
            AND (
                -- Count scheduled donations for this date and blood bank
                (SELECT COUNT(*)
                FROM scheduled_donations sd
                WHERE sd.blood_bank_id = bb.id
                AND DATE(sd.scheduled_date) = p_date
                AND sd.status != 'cancelled') < 
                -- Total capacity for this day at the blood bank
                (SELECT COALESCE(SUM(COALESCE(bbs2.capacity, bbs2.max_donors_per_slot)), 0)
                FROM blood_bank_slots bbs2
                WHERE bbs2.blood_bank_id = bb.id
                AND bbs2.day_of_week = v_day_of_week)
            )
        ) as has_slots,
        -- Simple estimation: 2 minutes per km (could be replaced with actual API call)
        (
            6371 * acos(
                cos(radians(p_donor_latitude)) * cos(radians(bb.latitude)) *
                cos(radians(bb.longitude) - radians(p_donor_longitude)) +
                sin(radians(p_donor_latitude)) * sin(radians(bb.latitude))
            ) * 2
        )::INTEGER as estimated_time_minutes
    FROM 
        blood_banks bb
    WHERE
        bb.is_verified = true
        AND (
            -- Calculate distance using Haversine formula
            6371 * acos(
                cos(radians(p_donor_latitude)) * cos(radians(bb.latitude)) *
                cos(radians(bb.longitude) - radians(p_donor_longitude)) +
                sin(radians(p_donor_latitude)) * sin(radians(bb.latitude))
            )
        ) <= p_radius_km
    ORDER BY
        has_slots DESC, -- Show blood banks with slots first
        distance_km ASC; -- Then order by distance
END;
$$;

-- Create function to get available slots for a specific blood bank and date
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
BEGIN
    -- Get the day of week for the provided date (0 = Sunday, 6 = Saturday)
    v_day_of_week := EXTRACT(DOW FROM p_date);
    
    RETURN QUERY
    SELECT 
        bbs.id as slot_id,
        bbs.start_time,
        bbs.end_time,
        -- Calculate available spots
        GREATEST(0, COALESCE(bbs.capacity, bbs.max_donors_per_slot) - (
            SELECT COUNT(*)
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
        AND bbs.day_of_week = v_day_of_week
    ORDER BY
        bbs.start_time;
END;
$$;

-- Create function to find available hospitals with slots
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
    -- Get the day of week for the provided date as text ('Monday', 'Tuesday', etc.)
    SELECT TO_CHAR(p_date, 'Day') INTO v_day_of_week;
    v_day_of_week := TRIM(v_day_of_week);
    
    RETURN QUERY
    SELECT 
        h.id as hospital_id,
        h.name,
        h.address,
        h.phone,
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

-- Create a function to get hospital slots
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
    -- Get the day of week as text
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

-- Update blood_bank_slots to have capacity field
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT FROM information_schema.columns 
    WHERE table_schema = 'public' 
    AND table_name = 'blood_bank_slots' 
    AND column_name = 'capacity'
  ) THEN
    ALTER TABLE public.blood_bank_slots 
    ADD COLUMN capacity INTEGER;
    
    -- Copy data from max_donors_per_slot to capacity
    UPDATE public.blood_bank_slots
    SET capacity = max_donors_per_slot;
  END IF;
END
$$;

-- Force a schema cache refresh
NOTIFY pgrst, 'reload schema'; 