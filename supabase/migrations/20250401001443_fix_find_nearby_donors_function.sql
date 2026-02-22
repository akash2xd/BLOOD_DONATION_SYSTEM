-- Drop existing function with all parameter variations
DO $$
BEGIN
    -- Drop all versions of the function
    DROP FUNCTION IF EXISTS public.find_nearby_donors(text, double precision, double precision, double precision);
    
    -- Also try dropping without parameters (will only work if we know the exact signature)
    BEGIN
        DROP FUNCTION public.find_nearby_donors();
    EXCEPTION WHEN OTHERS THEN
        -- Ignore any errors
    END;
END $$;

-- Create the fixed version
CREATE OR REPLACE FUNCTION public.find_nearby_donors_v2(
    p_blood_type TEXT,
    p_lat DOUBLE PRECISION,
    p_lng DOUBLE PRECISION,
    p_radius_km DOUBLE PRECISION DEFAULT 10
)
RETURNS TABLE (
    donor_id UUID,
    user_id UUID,
    first_name TEXT,
    last_name TEXT,
    donor_blood_type TEXT,
    distance_km DOUBLE PRECISION,
    latitude DOUBLE PRECISION,
    longitude DOUBLE PRECISION
)
AS $$
BEGIN
    RETURN QUERY
    SELECT 
        d.id AS donor_id,
        d.user_id,
        d.first_name,
        d.last_name,
        d.blood_type AS donor_blood_type,
        (
            6371 * acos(
                cos(radians(p_lat)) * cos(radians(d.latitude)) *
                cos(radians(d.longitude) - radians(p_lng)) +
                sin(radians(p_lat)) * sin(radians(d.latitude))
            )
        ) AS distance_km,
        d.latitude,
        d.longitude
    FROM 
        donors d
    WHERE 
        d.blood_type = p_blood_type
        AND d.is_available = true
        AND d.latitude IS NOT NULL
        AND d.longitude IS NOT NULL
        AND (
            6371 * acos(
                cos(radians(p_lat)) * cos(radians(d.latitude)) *
                cos(radians(d.longitude) - radians(p_lng)) +
                sin(radians(p_lat)) * sin(radians(d.latitude))
            )
        ) <= p_radius_km
    ORDER BY 
        distance_km ASC;
END;
$$ LANGUAGE plpgsql;
