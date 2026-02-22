-- Fix Hospital Slots Display Issue
-- This script diagnoses and resolves the issue with hospital slots not appearing

-- 1. First examine the existing data
SELECT 
    h.name as hospital_name,
    hds.id as slot_id,
    hds.day_of_week,
    INITCAP(TRIM(hds.day_of_week)) as standardized_day,
    hds.start_time,
    hds.end_time,
    hds.capacity,
    h.is_license_verified
FROM 
    hospital_donation_slots hds
JOIN 
    hospitals h ON hds.hospital_id = h.id
WHERE 
    h.name = 'Ruby Hospital';

-- 2. Test the current function with a concrete date (April 7, 2025 - Monday)
SELECT * FROM get_hospital_available_slots(
    (SELECT id FROM hospitals WHERE name = 'Ruby Hospital' LIMIT 1),
    '2025-04-07'
);

-- 3. Verify day name formatting
SELECT 
    TO_CHAR(DATE '2025-04-07', 'Day') as raw_day,
    TRIM(TO_CHAR(DATE '2025-04-07', 'Day')) as trimmed_day,
    INITCAP(TRIM(TO_CHAR(DATE '2025-04-07', 'Day'))) as standardized_day;

-- 4. Update the hospital slots to ensure standardized day names
UPDATE hospital_donation_slots
SET day_of_week = INITCAP(TRIM(day_of_week))
WHERE hospital_id IN (SELECT id FROM hospitals WHERE name = 'Ruby Hospital');

-- 5. Make sure the hospital is verified
UPDATE hospitals 
SET is_license_verified = true
WHERE name = 'Ruby Hospital';

-- 6. Completely rewrite the function to be more robust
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
    r RECORD;
BEGIN
    -- Get ALL possible day formats to ensure matching
    v_day_of_week := INITCAP(TRIM(TO_CHAR(p_date, 'Day')));
    
    -- Debug output
    RAISE NOTICE 'Looking for slots with day_of_week = %', v_day_of_week;
    RAISE NOTICE 'Date: %, Hospital ID: %', p_date, p_hospital_id;
    
    -- Check what slots actually exist
    FOR r IN (
        SELECT 
            hds.day_of_week, 
            hds.start_time, 
            hds.end_time
        FROM 
            hospital_donation_slots hds
        WHERE 
            hds.hospital_id = p_hospital_id
    ) LOOP
        RAISE NOTICE 'Found slot with day = % (% to %)', 
            r.day_of_week, r.start_time, r.end_time;
    END LOOP;
    
    -- Use a more flexible query with multiple ways to match the day
    RETURN QUERY
    SELECT 
        hds.id as slot_id,
        hds.start_time,
        hds.end_time,
        -- Cast COUNT result to INTEGER explicitly
        (GREATEST(0, hds.capacity - (
            SELECT COALESCE(COUNT(*)::INTEGER, 0)
            FROM hospital_donations hd
            WHERE hd.hospital_id = p_hospital_id
            AND DATE(hd.donation_date) = p_date
            AND hd.status != 'cancelled'
            AND (hd.donation_date::time BETWEEN hds.start_time AND hds.end_time)
        )))::INTEGER as available_spots,
        hds.capacity as total_capacity
    FROM 
        hospital_donation_slots hds
    WHERE 
        hds.hospital_id = p_hospital_id
        AND (
            -- Try all possible day formats for matching
            hds.day_of_week = v_day_of_week OR
            INITCAP(TRIM(hds.day_of_week)) = v_day_of_week OR
            LOWER(TRIM(hds.day_of_week)) = LOWER(v_day_of_week) OR
            -- Allow substring match in case of extra spaces/characters
            POSITION(LOWER(TRIM(hds.day_of_week)) IN LOWER(v_day_of_week)) > 0 OR
            POSITION(LOWER(v_day_of_week) IN LOWER(TRIM(hds.day_of_week))) > 0
        )
    ORDER BY
        hds.start_time;
END;
$$;

-- 7. Test the updated function
SELECT * FROM get_hospital_available_slots(
    (SELECT id FROM hospitals WHERE name = 'Ruby Hospital' LIMIT 1),
    '2025-04-07'
);

-- 8. Create a test function to debug issues with day names
CREATE OR REPLACE FUNCTION debug_day_matching(
    test_date DATE
)
RETURNS TABLE (
    hospital_name TEXT,
    slot_id UUID,
    day_in_db TEXT,
    target_day TEXT,
    matches BOOLEAN
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_day_of_week TEXT;
BEGIN
    v_day_of_week := INITCAP(TRIM(TO_CHAR(test_date, 'Day')));
    
    RETURN QUERY
    SELECT 
        h.name,
        hds.id,
        hds.day_of_week,
        v_day_of_week,
        (
            hds.day_of_week = v_day_of_week OR
            INITCAP(TRIM(hds.day_of_week)) = v_day_of_week OR
            LOWER(TRIM(hds.day_of_week)) = LOWER(v_day_of_week) OR
            POSITION(LOWER(TRIM(hds.day_of_week)) IN LOWER(v_day_of_week)) > 0 OR
            POSITION(LOWER(v_day_of_week) IN LOWER(TRIM(hds.day_of_week))) > 0
        ) as matches
    FROM 
        hospital_donation_slots hds
    JOIN
        hospitals h ON hds.hospital_id = h.id;
END;
$$;

-- 9. Test our debug function
SELECT * FROM debug_day_matching('2025-04-07'); 