-- Debug the day format issue
-- Check what TO_CHAR returns for Monday
SELECT TO_CHAR(DATE '2025-04-07', 'Day') AS formatted_day_with_spaces;

-- Check after trimming
SELECT TRIM(TO_CHAR(DATE '2025-04-07', 'Day')) AS formatted_day_trimmed;

-- Check exact format of day_of_week in the table
SELECT day_of_week, LENGTH(day_of_week) FROM hospital_donation_slots WHERE day_of_week = 'Monday' LIMIT 1;

-- Verify Ruby Hospital data
SELECT * FROM hospitals WHERE name = 'Ruby Hospital';

-- Create a test function to debug the issue
CREATE OR REPLACE FUNCTION debug_hospital_slots(
    p_date DATE
)
RETURNS TABLE (
    hospital_name TEXT,
    day_from_param TEXT,
    day_in_slot TEXT,
    do_they_match BOOLEAN
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_day_of_week TEXT;
BEGIN
    SELECT TO_CHAR(p_date, 'Day') INTO v_day_of_week;
    v_day_of_week := TRIM(v_day_of_week);
    
    RETURN QUERY
    SELECT 
        h.name,
        v_day_of_week,
        hds.day_of_week,
        v_day_of_week = hds.day_of_week
    FROM 
        hospitals h
    JOIN
        hospital_donation_slots hds ON h.id = hds.hospital_id
    WHERE
        h.is_license_verified = true;
END;
$$;

-- Test with April 7, 2025 (a Monday)
SELECT * FROM debug_hospital_slots(DATE '2025-04-07'); 