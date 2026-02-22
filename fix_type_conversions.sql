-- COMPREHENSIVE SOLUTION FOR POSTGRES COMPATIBILITY ISSUES
-- This script fixes all the time-related functions for cross-version compatibility

-- 1. First check PostgreSQL version
DO $$
BEGIN
    RAISE NOTICE 'PostgreSQL version: %', version();
END $$;

-- 2. Fix get_hospital_available_slots to handle integer/bigint type mismatch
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
    v_day_of_week := INITCAP(TRIM(TO_CHAR(p_date, 'Day')));
    
    RETURN QUERY
    SELECT 
        hds.id as slot_id,
        hds.start_time,
        hds.end_time,
        -- Cast COUNT result to INTEGER explicitly
        (GREATEST(0, hds.capacity - (
            SELECT COUNT(*)::INTEGER
            FROM hospital_donations hd
            WHERE hd.hospital_id = p_hospital_id
            AND DATE(hd.donation_date) = p_date
            AND hd.status != 'cancelled'
            AND (hd.donation_date::time BETWEEN hds.start_time AND hds.end_time)
        )))::INTEGER as available_spots,  -- Double cast to ensure INTEGER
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

-- 3. Create get_available_slots without using generate_series on time types
DROP FUNCTION IF EXISTS get_available_slots;

CREATE OR REPLACE FUNCTION get_available_slots(
    p_blood_bank_id UUID,
    p_date DATE
)
RETURNS TABLE (
    slot_time TIME,
    available BOOLEAN
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_day_of_week INTEGER;
    v_start_time TIME;
    v_end_time TIME;
    v_slot TIME;
    v_hour INTEGER;
    v_capacity INTEGER;
    v_used INTEGER;
BEGIN
    -- Get the day of week for the provided date (0 = Sunday, 6 = Saturday)
    v_day_of_week := EXTRACT(DOW FROM p_date);
    
    -- Find the operating hours for this blood bank on this day
    SELECT MIN(bs.start_time), MAX(bs.end_time - INTERVAL '1 hour')
    INTO v_start_time, v_end_time
    FROM blood_bank_slots bs
    WHERE bs.blood_bank_id = p_blood_bank_id
    AND bs.day_of_week = v_day_of_week;
    
    -- If no operating hours found, return empty result
    IF v_start_time IS NULL THEN
        RETURN;
    END IF;
    
    -- Get start and end hours
    v_hour := EXTRACT(HOUR FROM v_start_time)::INTEGER;
    
    -- Loop through each hour and create slots
    WHILE v_hour <= EXTRACT(HOUR FROM v_end_time)::INTEGER LOOP
        -- Create the slot time (hour:00)
        v_slot := make_time(v_hour, 0, 0);
        
        -- Get capacity for this slot
        SELECT COALESCE(MAX(COALESCE(bs.capacity, bs.max_donors_per_slot)), 5)
        INTO v_capacity
        FROM blood_bank_slots bs
        WHERE bs.blood_bank_id = p_blood_bank_id
        AND bs.day_of_week = v_day_of_week
        AND v_slot BETWEEN bs.start_time AND bs.end_time;
        
        -- Count used slots
        SELECT COALESCE(COUNT(*), 0)
        INTO v_used
        FROM scheduled_donations sd
        WHERE sd.blood_bank_id = p_blood_bank_id
        AND DATE(sd.scheduled_date) = p_date
        AND EXTRACT(HOUR FROM sd.scheduled_date)::INTEGER = v_hour
        AND sd.status != 'cancelled';
        
        -- Return this slot
        slot_time := v_slot;
        available := v_used < v_capacity;
        RETURN NEXT;
        
        -- Next hour
        v_hour := v_hour + 1;
    END LOOP;
END;
$$;

-- 4. Test the get_available_slots function
DO $$
DECLARE
    test_date DATE := '2025-04-07';
    v_blood_bank_id UUID;
    r RECORD;
BEGIN
    -- Get a blood bank ID for testing
    SELECT id INTO v_blood_bank_id FROM blood_banks LIMIT 1;
    
    -- Show what we're testing
    RAISE NOTICE 'Testing get_available_slots with blood bank ID: %, date: %', 
                 v_blood_bank_id, test_date;
    
    -- Check if the blood bank has slots for this day
    FOR r IN (
        SELECT * FROM blood_bank_slots 
        WHERE blood_bank_id = v_blood_bank_id 
        AND day_of_week = EXTRACT(DOW FROM test_date)
    ) LOOP
        RAISE NOTICE 'Blood bank slot: day_of_week=%, start_time=%, end_time=%, capacity=%',
                    r.day_of_week, r.start_time, r.end_time, 
                    COALESCE(r.capacity, r.max_donors_per_slot);
    END LOOP;
    
    -- Test the function
    RAISE NOTICE 'Available slots:';
    FOR r IN (
        SELECT * FROM get_available_slots(v_blood_bank_id, test_date)
    ) LOOP
        RAISE NOTICE 'Slot time: %, available: %', r.slot_time, r.available;
    END LOOP;
END $$; 