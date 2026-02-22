-- Ensure data consistency across the system
-- This migration adds checks and fixes to make sure data integrity is maintained

-- Make sure any existing donor has a valid user_id
DO $$
BEGIN
    -- Remove any donors with NULL user_id (which should not happen, but just in case)
    DELETE FROM donors WHERE user_id IS NULL;
    
    -- Remove any donors whose user_id doesn't exist in auth.users
    DELETE FROM donors 
    WHERE NOT EXISTS (
        SELECT 1 FROM auth.users WHERE auth.users.id = donors.user_id
    );
    
    -- Remove any user_locations with NULL user_id
    DELETE FROM user_locations WHERE user_id IS NULL;
    
    -- Remove any user_locations whose user_id doesn't exist in auth.users
    DELETE FROM user_locations 
    WHERE NOT EXISTS (
        SELECT 1 FROM auth.users WHERE auth.users.id = user_locations.user_id
    );
    
    -- Ensure all profiles have corresponding auth.users
    DELETE FROM profiles 
    WHERE NOT EXISTS (
        SELECT 1 FROM auth.users WHERE auth.users.id = profiles.id
    );
END $$;

-- Ensure donor locations are in sync with user_locations
DO $$
BEGIN
    -- Update donor locations from user_locations where available
    UPDATE donors d
    SET 
        latitude = ul.latitude,
        longitude = ul.longitude,
        updated_at = now()
    FROM user_locations ul
    WHERE d.user_id = ul.user_id
    AND (d.latitude IS NULL OR d.longitude IS NULL)
    AND ul.latitude IS NOT NULL
    AND ul.longitude IS NOT NULL;
    
    -- Update user_locations from donors where available
    INSERT INTO user_locations (user_id, blood_type, latitude, longitude, is_available)
    SELECT 
        d.user_id,
        d.blood_type,
        d.latitude,
        d.longitude,
        d.is_available
    FROM donors d
    WHERE NOT EXISTS (
        SELECT 1 FROM user_locations ul WHERE ul.user_id = d.user_id
    )
    AND d.latitude IS NOT NULL
    AND d.longitude IS NOT NULL
    ON CONFLICT (user_id) DO NOTHING;
END $$;

-- Ensure proper indices exist on all location tables
DO $$
BEGIN
    -- Make sure indices exist on user_locations
    IF NOT EXISTS (SELECT 1 FROM pg_indexes WHERE tablename = 'user_locations' AND indexname = 'user_locations_blood_type_idx') THEN
        CREATE INDEX user_locations_blood_type_idx ON user_locations(blood_type);
    END IF;
    
    IF NOT EXISTS (SELECT 1 FROM pg_indexes WHERE tablename = 'user_locations' AND indexname = 'user_locations_is_available_idx') THEN
        CREATE INDEX user_locations_is_available_idx ON user_locations(is_available);
    END IF;
    
    IF NOT EXISTS (SELECT 1 FROM pg_indexes WHERE tablename = 'user_locations' AND indexname = 'user_locations_last_updated_idx') THEN
        CREATE INDEX user_locations_last_updated_idx ON user_locations(last_updated);
    END IF;
    
    -- Make sure spatial index exists if PostGIS is available
    IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'postgis') THEN
        IF NOT EXISTS (SELECT 1 FROM pg_indexes WHERE tablename = 'user_locations' AND indexname = 'user_locations_coordinates_idx') THEN
            CREATE INDEX user_locations_coordinates_idx ON user_locations USING gist (
                ST_SetSRID(ST_MakePoint(longitude, latitude), 4326)
            );
        END IF;
    END IF;
END $$;

-- Drop the existing function to avoid return type issues
DROP FUNCTION IF EXISTS find_matching_donors(text, double precision, double precision, double precision);

-- Make sure the function to find matching donors exists with a new name
CREATE OR REPLACE FUNCTION find_matching_donors_v2(
    p_blood_type TEXT,
    p_latitude DOUBLE PRECISION,
    p_longitude DOUBLE PRECISION,
    p_radius_km DOUBLE PRECISION DEFAULT 10
)
RETURNS TABLE (
    user_id UUID,
    blood_type TEXT,
    latitude DOUBLE PRECISION,
    longitude DOUBLE PRECISION,
    distance_km DOUBLE PRECISION,
    last_updated TIMESTAMP WITH TIME ZONE,
    donor_id UUID,
    first_name TEXT,
    last_name TEXT
) AS $$
BEGIN
    IF EXISTS (SELECT 1 FROM information_schema.tables WHERE table_name = 'donors') THEN
        RETURN QUERY
        SELECT 
            ul.user_id,
            ul.blood_type,
            ul.latitude,
            ul.longitude,
            (
                6371 * acos(
                    cos(radians(p_latitude)) * cos(radians(ul.latitude)) *
                    cos(radians(ul.longitude) - radians(p_longitude)) +
                    sin(radians(p_latitude)) * sin(radians(ul.latitude))
                )
            ) as distance_km,
            ul.last_updated,
            d.id as donor_id,
            d.first_name,
            d.last_name
        FROM user_locations ul
        LEFT JOIN donors d ON d.user_id = ul.user_id
        WHERE ul.is_available = true
        AND ul.blood_type = p_blood_type
        AND (
            6371 * acos(
                cos(radians(p_latitude)) * cos(radians(ul.latitude)) *
                cos(radians(ul.longitude) - radians(p_longitude)) +
                sin(radians(p_latitude)) * sin(radians(ul.latitude))
            )
        ) <= p_radius_km
        ORDER BY distance_km;
    ELSE
        RETURN QUERY
        SELECT 
            ul.user_id,
            ul.blood_type,
            ul.latitude,
            ul.longitude,
            (
                6371 * acos(
                    cos(radians(p_latitude)) * cos(radians(ul.latitude)) *
                    cos(radians(ul.longitude) - radians(p_longitude)) +
                    sin(radians(p_latitude)) * sin(radians(ul.latitude))
                )
            ) as distance_km,
            ul.last_updated,
            NULL::uuid as donor_id,
            NULL::text as first_name,
            NULL::text as last_name
        FROM user_locations ul
        WHERE ul.is_available = true
        AND ul.blood_type = p_blood_type
        AND (
            6371 * acos(
                cos(radians(p_latitude)) * cos(radians(ul.latitude)) *
                cos(radians(ul.longitude) - radians(p_longitude)) +
                sin(radians(p_latitude)) * sin(radians(ul.latitude))
            )
        ) <= p_radius_km
        ORDER BY distance_km;
    END IF;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER; 