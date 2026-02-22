-- Drop existing functions if they exist
DROP FUNCTION IF EXISTS find_matching_donors(text, double precision, double precision, double precision);
DROP FUNCTION IF EXISTS calculate_distance(double precision, double precision, double precision, double precision);

-- Create function to calculate distance between two points
CREATE OR REPLACE FUNCTION calculate_distance(
    lat1 double precision,
    lon1 double precision,
    lat2 double precision,
    lon2 double precision
) RETURNS double precision AS $$
BEGIN
    RETURN (
        6371 * acos(
            cos(radians(lat1)) * cos(radians(lat2)) *
            cos(radians(lon2) - radians(lon1)) +
            sin(radians(lat1)) * sin(radians(lat2))
        )
    );
END;
$$ LANGUAGE plpgsql;

-- Create function to find matching donors
CREATE OR REPLACE FUNCTION find_matching_donors(
    p_blood_type text,
    lat double precision,
    lng double precision,
    radius_km double precision DEFAULT 10
) RETURNS TABLE (
    id uuid,
    user_id uuid,
    blood_type text,
    latitude double precision,
    longitude double precision,
    distance double precision,
    user_name text,
    user_avatar text
) AS $$
BEGIN
    RETURN QUERY
    SELECT
        ul.id,
        ul.user_id,
        ul.blood_type,
        ul.latitude,
        ul.longitude,
        calculate_distance(lat, lng, ul.latitude, ul.longitude) as distance,
        COALESCE(p.full_name, 'Anonymous User') as user_name,
        p.avatar_url as user_avatar
    FROM user_locations ul
    LEFT JOIN profiles p ON p.id = ul.user_id
    WHERE
        ul.blood_type = $1
        AND calculate_distance(lat, lng, ul.latitude, ul.longitude) <= $4
        AND ul.is_available = true
    ORDER BY distance
    LIMIT 50;
END;
$$ LANGUAGE plpgsql; 