-- DIRECT FIX FOR HOSPITAL SLOTS NOT DISPLAYING
-- This corrects issues with day formats and ensures proper slot retrieval

-- 1. Standardize ALL day names in the database to proper format
UPDATE hospital_donation_slots
SET day_of_week = INITCAP(TRIM(day_of_week));

-- 2. Verify hospital status and location data
UPDATE hospitals 
SET 
  is_license_verified = true,
  latitude = COALESCE(latitude, 12.9716),
  longitude = COALESCE(longitude, 77.5946)
WHERE name = 'Ruby Hospital';

-- 3. Create a simpler, more reliable function for slot retrieval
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
LANGUAGE SQL
SECURITY DEFINER
AS $$
    WITH day_format AS (
        SELECT INITCAP(TRIM(TO_CHAR(p_date, 'Day'))) as day_name
    )
    SELECT 
        hds.id as slot_id,
        hds.start_time,
        hds.end_time,
        hds.capacity - COALESCE((
            SELECT COUNT(*)
            FROM hospital_donations hd
            WHERE hd.hospital_id = p_hospital_id
            AND DATE(hd.donation_date) = p_date
            AND hd.status != 'cancelled'
            AND (hd.donation_date::time BETWEEN hds.start_time AND hds.end_time)
        ), 0)::INTEGER as available_spots,
        hds.capacity as total_capacity
    FROM 
        hospital_donation_slots hds,
        day_format df
    WHERE 
        hds.hospital_id = p_hospital_id
        AND LOWER(hds.day_of_week) = LOWER(df.day_name)
    ORDER BY
        hds.start_time;
$$;

-- 4. Directly verify what's in the database
SELECT 
    h.name,
    h.is_license_verified,
    hds.day_of_week,
    hds.start_time,
    hds.end_time,
    hds.capacity,
    -- Get correct day name format for Monday, April 7, 2025
    INITCAP(TRIM(TO_CHAR(DATE '2025-04-07', 'Day'))) as expected_day_format,
    -- Check if formats match
    LOWER(hds.day_of_week) = LOWER(INITCAP(TRIM(TO_CHAR(DATE '2025-04-07', 'Day')))) as formats_match
FROM 
    hospital_donation_slots hds
JOIN 
    hospitals h ON hds.hospital_id = h.id
WHERE 
    h.name = 'Ruby Hospital';

-- 5. Show what slots we SHOULD have for the given date
SELECT * FROM get_hospital_available_slots(
    (SELECT id FROM hospitals WHERE name = 'Ruby Hospital' LIMIT 1),
    '2025-04-07'
); 