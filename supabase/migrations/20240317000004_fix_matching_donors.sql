-- Drop existing policies if they exist
DROP POLICY IF EXISTS "Users can view all user locations" ON user_locations;
DROP POLICY IF EXISTS "Users can update their own location" ON user_locations;
DROP POLICY IF EXISTS "Users can insert their own location" ON user_locations;

-- First, ensure the user_locations table exists
CREATE TABLE IF NOT EXISTS user_locations (
    id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
    user_id UUID REFERENCES auth.users(id) NOT NULL,
    blood_type TEXT NOT NULL,
    latitude DOUBLE PRECISION NOT NULL,
    longitude DOUBLE PRECISION NOT NULL,
    is_available BOOLEAN DEFAULT true,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT TIMEZONE('utc'::text, NOW()) NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT TIMEZONE('utc'::text, NOW()) NOT NULL
);

-- Enable RLS
ALTER TABLE user_locations ENABLE ROW LEVEL SECURITY;

-- Create policies
CREATE POLICY "Users can view all user locations"
    ON user_locations FOR SELECT
    TO authenticated
    USING (true);

CREATE POLICY "Users can update their own location"
    ON user_locations FOR UPDATE
    TO authenticated
    USING (auth.uid() = user_id)
    WITH CHECK (auth.uid() = user_id);

CREATE POLICY "Users can insert their own location"
    ON user_locations FOR INSERT
    TO authenticated
    WITH CHECK (auth.uid() = user_id);

-- Drop existing function if it exists
DROP FUNCTION IF EXISTS find_matching_donors(text, double precision, double precision, double precision);

-- Create the find_matching_donors function
CREATE OR REPLACE FUNCTION find_matching_donors(
    p_blood_type TEXT,
    lat DOUBLE PRECISION,
    lng DOUBLE PRECISION,
    radius_km DOUBLE PRECISION DEFAULT 10
)
RETURNS TABLE (
    id UUID,
    user_id UUID,
    blood_type TEXT,
    latitude DOUBLE PRECISION,
    longitude DOUBLE PRECISION,
    distance DOUBLE PRECISION,
    user_name TEXT,
    user_avatar TEXT
) AS $$
DECLARE
    earth_radius_km CONSTANT DOUBLE PRECISION := 6371;
BEGIN
    RETURN QUERY
    WITH distances AS (
        SELECT 
            ul.*,
            earth_radius_km * 2 * asin(
                sqrt(
                    sin(radians((ul.latitude - lat)/2))^2 +
                    cos(radians(lat)) * cos(radians(ul.latitude)) *
                    sin(radians((ul.longitude - lng)/2))^2
                )
            ) AS distance,
            p.full_name AS user_name,
            p.avatar_url AS user_avatar
        FROM user_locations ul
        LEFT JOIN auth.users u ON u.id = ul.user_id
        LEFT JOIN public.profiles p ON p.id = ul.user_id
        WHERE ul.blood_type = p_blood_type
            AND ul.is_available = true
    )
    SELECT 
        d.id,
        d.user_id,
        d.blood_type,
        d.latitude,
        d.longitude,
        d.distance,
        COALESCE(d.user_name, 'Anonymous User') as user_name,
        d.user_avatar
    FROM distances d
    WHERE d.distance <= radius_km
    ORDER BY d.distance
    LIMIT 50;
END;
$$ LANGUAGE plpgsql; 