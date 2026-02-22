-- Fix both donation slot functions for better compatibility

-- First, fix the get_hospital_available_slots to handle the type mismatch
DROP FUNCTION IF EXISTS get_hospital_available_slots;

CREATE OR REPLACE FUNCTION get_hospital_available_slots(
    p_hospital_id UUID,
    p_date DATE
)
RETURNS TABLE (
    slot_id UUID,
    start_time TIME,
    end_time TIME,
    available_spots INTEGER,  -- Ensure this is INTEGER not BIGINT
    total_capacity INTEGER
)
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
    v_day_of_week TEXT;
BEGIN
    -- Get standardized day name
    v_day_of_week := INITCAP(TRIM(TO_CHAR(p_date, 'Day')));
    
    RETURN QUERY
    SELECT 
        hds.id as slot_id,
        hds.start_time,
        hds.end_time,
        -- Calculate available spots with explicit cast to INTEGER
        GREATEST(0, hds.capacity - (
            SELECT COUNT(*)::INTEGER  -- Explicitly cast COUNT to INTEGER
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

-- Now create or recreate the get_available_slots function
DROP FUNCTION IF EXISTS get_available_slots;

-- This function generates hourly slots and checks availability for each
CREATE OR REPLACE FUNCTION public.get_available_slots(
    p_blood_bank_id UUID,
    p_date DATE
)
RETURNS TABLE (
    slot_time TIME,
    available BOOLEAN
)
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
    v_day_of_week INTEGER;
BEGIN
    -- Get the day of week for the provided date (0 = Sunday, 6 = Saturday)
    v_day_of_week := EXTRACT(DOW FROM p_date);
    
    -- For PostgreSQL 12+ we need explicit type casts for generate_series with time
    RETURN QUERY
    SELECT 
        (gs)::TIME as slot_time,
        (
            SELECT COALESCE((
                -- Count scheduled donations for this time slot
                SELECT COUNT(*)
                FROM scheduled_donations sd
                WHERE sd.blood_bank_id = p_blood_bank_id
                AND DATE(sd.scheduled_date) = p_date
                AND sd.scheduled_date::TIME BETWEEN gs::TIME AND (gs + INTERVAL '1 hour')::TIME
                AND sd.status != 'cancelled'
            ), 0) < COALESCE((
                -- Get capacity for this slot
                SELECT COALESCE(bs.capacity, bs.max_donors_per_slot)
                FROM blood_bank_slots bs
                WHERE bs.blood_bank_id = p_blood_bank_id
                AND bs.day_of_week = v_day_of_week
                AND gs::TIME BETWEEN bs.start_time AND bs.end_time
            ), 5)
        ) as available
    FROM (
        -- Generate hourly slots from blood bank's operating hours
        SELECT 
            generate_series(
                bs.start_time::TIME,  -- Explicit cast to TIME
                (bs.end_time - INTERVAL '1 hour')::TIME,  -- Subtract 1 hour and cast to TIME
                INTERVAL '1 hour'
            ) as gs
        FROM blood_bank_slots bs
        WHERE bs.blood_bank_id = p_blood_bank_id
        AND bs.day_of_week = v_day_of_week
    ) subquery;
END;
$$; 