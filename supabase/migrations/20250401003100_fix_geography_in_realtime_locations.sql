-- Fix realtime_locations table that might use geography type
-- This creates a version that doesn't rely on PostGIS

-- Drop the table if it exists
DROP TABLE IF EXISTS public.realtime_locations;

-- Create the table without geography type
CREATE TABLE IF NOT EXISTS public.realtime_locations (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID REFERENCES auth.users(id) ON DELETE CASCADE NOT NULL,
    latitude DOUBLE PRECISION NOT NULL,
    longitude DOUBLE PRECISION NOT NULL,
    accuracy DOUBLE PRECISION,
    altitude DOUBLE PRECISION,
    altitude_accuracy DOUBLE PRECISION,
    heading DOUBLE PRECISION,
    speed DOUBLE PRECISION,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL
);

-- Create indices
CREATE INDEX IF NOT EXISTS idx_realtime_locations_user_id ON realtime_locations(user_id);
CREATE INDEX IF NOT EXISTS idx_realtime_locations_created_at ON realtime_locations(created_at DESC);

-- Drop existing function to avoid parameter name conflicts
DROP FUNCTION IF EXISTS calculate_distance(DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION);

-- Distance calculation function using Haversine formula
CREATE OR REPLACE FUNCTION calculate_distance(
    lat1 DOUBLE PRECISION,
    lon1 DOUBLE PRECISION,
    lat2 DOUBLE PRECISION,
    lon2 DOUBLE PRECISION
) RETURNS DOUBLE PRECISION AS $$
DECLARE
    R CONSTANT DOUBLE PRECISION := 6371000; -- Earth radius in meters
    phi1 DOUBLE PRECISION;
    phi2 DOUBLE PRECISION;
    delta_phi DOUBLE PRECISION;
    delta_lambda DOUBLE PRECISION;
    a DOUBLE PRECISION;
    c DOUBLE PRECISION;
    distance DOUBLE PRECISION;
BEGIN
    -- Convert latitudes to radians
    phi1 := radians(lat1);
    phi2 := radians(lat2);
    
    -- Calculate differences
    delta_phi := radians(lat2 - lat1);
    delta_lambda := radians(lon2 - lon1);
    
    -- Calculate haversine formula
    a := sin(delta_phi/2) * sin(delta_phi/2) +
        cos(phi1) * cos(phi2) *
        sin(delta_lambda/2) * sin(delta_lambda/2);
    c := 2 * atan2(sqrt(a), sqrt(1-a));
    
    -- Calculate distance in meters
    distance := R * c;
    
    RETURN distance;
END;
$$ LANGUAGE plpgsql IMMUTABLE;

-- Drop existing function to avoid parameter conflicts
DROP FUNCTION IF EXISTS find_nearby_users(DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION);

-- Function to find nearby users
CREATE OR REPLACE FUNCTION find_nearby_users(
    p_latitude DOUBLE PRECISION,
    p_longitude DOUBLE PRECISION,
    p_radius_meters DOUBLE PRECISION DEFAULT 10000 -- 10 km default
) RETURNS TABLE (
    user_id UUID,
    latitude DOUBLE PRECISION,
    longitude DOUBLE PRECISION,
    distance_meters DOUBLE PRECISION,
    created_at TIMESTAMP WITH TIME ZONE
) AS $$
BEGIN
    -- First, use bounding box filter for efficiency
    -- 1 degree latitude is approximately 111 km
    -- 1 degree longitude varies, but we can use a rough approximation
    RETURN QUERY
    WITH nearby_locations AS (
        SELECT 
            rl.user_id,
            rl.latitude,
            rl.longitude,
            calculate_distance(p_latitude, p_longitude, rl.latitude, rl.longitude) AS distance,
            rl.created_at
        FROM 
            realtime_locations rl
        WHERE 
            rl.latitude BETWEEN (p_latitude - (p_radius_meters/111000)) AND (p_latitude + (p_radius_meters/111000))
            AND rl.longitude BETWEEN (p_longitude - (p_radius_meters/111000)) AND (p_longitude + (p_radius_meters/111000))
            -- Get the most recent location for each user
            AND rl.created_at = (
                SELECT MAX(created_at) 
                FROM realtime_locations 
                WHERE user_id = rl.user_id
            )
    )
    SELECT 
        nl.user_id,
        nl.latitude,
        nl.longitude,
        nl.distance AS distance_meters,
        nl.created_at
    FROM 
        nearby_locations nl
    WHERE 
        nl.distance <= p_radius_meters
    ORDER BY 
        nl.distance;
END;
$$ LANGUAGE plpgsql; 