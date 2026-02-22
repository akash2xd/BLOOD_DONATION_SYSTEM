-- First ensure the user_locations table exists
CREATE TABLE IF NOT EXISTS user_locations (
    id UUID DEFAULT uuid_generate_v4() PRIMARY KEY,
    user_id UUID REFERENCES auth.users(id),
    blood_type TEXT,
    latitude DOUBLE PRECISION,
    longitude DOUBLE PRECISION,
    is_available BOOLEAN DEFAULT true,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT TIMEZONE('utc'::text, NOW()),
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT TIMEZONE('utc'::text, NOW())
);

-- Enable RLS
ALTER TABLE user_locations ENABLE ROW LEVEL SECURITY;

-- Drop existing policy if it exists
DROP POLICY IF EXISTS "Enable read access for authenticated users" ON user_locations;

-- Create policy
CREATE POLICY "Enable read access for authenticated users"
    ON user_locations FOR SELECT
    TO authenticated
    USING (true);

-- Drop existing function if it exists
DROP FUNCTION IF EXISTS find_matching_donors;

-- Create a simpler version of the function
CREATE OR REPLACE FUNCTION find_matching_donors(
    p_blood_type text,
    lat double precision,
    lng double precision,
    radius_km double precision DEFAULT 10
) RETURNS json AS $$
BEGIN
    -- Simple version without distance calculation first
    RETURN (
        SELECT json_agg(
            json_build_object(
                'id', ul.id,
                'user_id', ul.user_id,
                'blood_type', ul.blood_type,
                'latitude', ul.latitude,
                'longitude', ul.longitude,
                'distance', 1.0,  -- Placeholder distance
                'user_name', COALESCE(p.full_name, 'Anonymous User'),
                'user_avatar', p.avatar_url
            )
        )
        FROM user_locations ul
        LEFT JOIN profiles p ON p.id = ul.user_id
        WHERE ul.blood_type = p_blood_type
        AND ul.is_available = true
    );
END;
$$ LANGUAGE plpgsql;

/* 
-- This test data insertion is now handled by a later migration
-- (20250401001700_fix_test_data_insertion.sql)
INSERT INTO user_locations (user_id, blood_type, latitude, longitude, is_available)
VALUES 
    ((SELECT id FROM auth.users LIMIT 1), 'A-', 22.480174, 88.333638, true)
ON CONFLICT DO NOTHING; 
*/ 