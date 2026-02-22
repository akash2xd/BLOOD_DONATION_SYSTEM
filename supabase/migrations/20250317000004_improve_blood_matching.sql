-- Drop the existing function
DROP FUNCTION IF EXISTS find_matching_donors(text, double precision, double precision, double precision);

-- Recreate with improved blood type compatibility and wider radius
CREATE OR REPLACE FUNCTION find_matching_donors(
    p_blood_type text,
    lat double precision,
    lng double precision,
    radius_km double precision DEFAULT 20
) RETURNS json AS $$
DECLARE
    compatible_blood_types text[];
BEGIN
    -- Define compatible blood types based on recipient blood type
    CASE p_blood_type
        WHEN 'A+' THEN 
            compatible_blood_types := ARRAY['A+', 'A-', 'O+', 'O-'];
        WHEN 'A-' THEN 
            compatible_blood_types := ARRAY['A-', 'O-'];
        WHEN 'B+' THEN 
            compatible_blood_types := ARRAY['B+', 'B-', 'O+', 'O-'];
        WHEN 'B-' THEN 
            compatible_blood_types := ARRAY['B-', 'O-'];
        WHEN 'AB+' THEN 
            compatible_blood_types := ARRAY['A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-'];
        WHEN 'AB-' THEN 
            compatible_blood_types := ARRAY['A-', 'B-', 'AB-', 'O-'];
        WHEN 'O+' THEN 
            compatible_blood_types := ARRAY['O+', 'O-'];
        WHEN 'O-' THEN 
            compatible_blood_types := ARRAY['O-'];
        ELSE
            -- Default to exact matching if blood type is invalid
            compatible_blood_types := ARRAY[p_blood_type];
    END CASE;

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
        WHERE ul.blood_type = ANY(compatible_blood_types)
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