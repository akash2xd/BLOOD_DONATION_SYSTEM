-- Drop the existing function
DROP FUNCTION IF EXISTS find_matching_donors(text, double precision, double precision, double precision);

-- Recreate with distance calculation
CREATE OR REPLACE FUNCTION find_matching_donors(
    p_blood_type text,
    lat double precision,
    lng double precision,
    radius_km double precision DEFAULT 10
) RETURNS json AS $$
BEGIN
    RETURN (
        SELECT json_agg(
            json_build_object(
                'id', ul.id,
                'user_id', ul.user_id,
                'blood_type', ul.blood_type,
                'latitude', ul.latitude,
                'longitude', ul.longitude,
                'distance', (
                    -- Haversine formula for distance calculation
                    6371 * acos(
                        cos(radians(lat)) * 
                        cos(radians(ul.latitude)) * 
                        cos(radians(ul.longitude) - radians(lng)) + 
                        sin(radians(lat)) * 
                        sin(radians(ul.latitude))
                    )
                ),
                'user_name', COALESCE(p.full_name, 'Anonymous User'),
                'user_avatar', p.avatar_url
            )
        )
        FROM user_locations ul
        LEFT JOIN profiles p ON p.id = ul.user_id
        WHERE ul.blood_type = p_blood_type
        AND ul.is_available = true
        AND (
            -- Filter by radius
            6371 * acos(
                cos(radians(lat)) * 
                cos(radians(ul.latitude)) * 
                cos(radians(ul.longitude) - radians(lng)) + 
                sin(radians(lat)) * 
                sin(radians(ul.latitude))
            )
        ) <= radius_km
        LIMIT 50
    );
END;
$$ LANGUAGE plpgsql; 