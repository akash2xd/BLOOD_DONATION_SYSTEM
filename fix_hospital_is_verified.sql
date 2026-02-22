-- Check if Ruby Hospital is set to be verified
SELECT id, name, is_license_verified FROM hospitals WHERE name = 'Ruby Hospital';

-- Update Ruby Hospital to be verified if not already
UPDATE hospitals 
SET is_license_verified = true 
WHERE name = 'Ruby Hospital' AND is_license_verified = false;

-- Check hospital latitude and longitude are properly set
-- These are needed for the distance calculations
SELECT id, name, latitude, longitude 
FROM hospitals
WHERE name = 'Ruby Hospital';

-- Set default latitude/longitude if missing (Bangalore coordinates)
UPDATE hospitals
SET latitude = 12.9716, longitude = 77.5946
WHERE name = 'Ruby Hospital' AND (latitude IS NULL OR longitude IS NULL);

-- Let's also update the blood bank finder function to use the same day format
DROP FUNCTION IF EXISTS find_blood_banks_with_slots;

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
        -- Simple estimation: 2 minutes per km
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