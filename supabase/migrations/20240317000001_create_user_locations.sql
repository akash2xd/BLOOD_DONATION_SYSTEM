-- Create user_locations table if it doesn't exist
CREATE TABLE IF NOT EXISTS public.user_locations (
    id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
    user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
    blood_type TEXT NOT NULL,
    latitude DOUBLE PRECISION NOT NULL,
    longitude DOUBLE PRECISION NOT NULL,
    last_updated TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL,
    is_available BOOLEAN DEFAULT true,
    CONSTRAINT valid_blood_type CHECK (blood_type IN ('A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-'))
);

-- Add last_updated column if it doesn't exist
DO $$ 
BEGIN 
    IF NOT EXISTS (
        SELECT 1 
        FROM information_schema.columns 
        WHERE table_name = 'user_locations' 
        AND column_name = 'last_updated'
    ) THEN
        ALTER TABLE public.user_locations 
        ADD COLUMN last_updated TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL;
    END IF;
END $$;

-- Enable RLS
ALTER TABLE public.user_locations ENABLE ROW LEVEL SECURITY;

-- Drop existing policies if they exist
DROP POLICY IF EXISTS "Users can view all locations" ON public.user_locations;
DROP POLICY IF EXISTS "Users can update their own location" ON public.user_locations;
DROP POLICY IF EXISTS "Users can insert their own location" ON public.user_locations;

-- Create policies
CREATE POLICY "Users can view all locations"
    ON public.user_locations
    FOR SELECT
    TO authenticated
    USING (true);

CREATE POLICY "Users can update their own location"
    ON public.user_locations
    FOR UPDATE
    TO authenticated
    USING (auth.uid() = user_id)
    WITH CHECK (auth.uid() = user_id);

CREATE POLICY "Users can insert their own location"
    ON public.user_locations
    FOR INSERT
    TO authenticated
    WITH CHECK (auth.uid() = user_id);

-- Drop existing indexes if they exist
DROP INDEX IF EXISTS user_locations_blood_type_idx;
DROP INDEX IF EXISTS user_locations_is_available_idx;
DROP INDEX IF EXISTS user_locations_last_updated_idx;

-- Create indexes if columns exist
DO $$ 
BEGIN 
    IF EXISTS (
        SELECT 1 
        FROM information_schema.columns 
        WHERE table_name = 'user_locations' 
        AND column_name = 'blood_type'
    ) THEN
        CREATE INDEX IF NOT EXISTS user_locations_blood_type_idx ON public.user_locations(blood_type);
    END IF;

    IF EXISTS (
        SELECT 1 
        FROM information_schema.columns 
        WHERE table_name = 'user_locations' 
        AND column_name = 'is_available'
    ) THEN
        CREATE INDEX IF NOT EXISTS user_locations_is_available_idx ON public.user_locations(is_available);
    END IF;

    IF EXISTS (
        SELECT 1 
        FROM information_schema.columns 
        WHERE table_name = 'user_locations' 
        AND column_name = 'last_updated'
    ) THEN
        CREATE INDEX IF NOT EXISTS user_locations_last_updated_idx ON public.user_locations(last_updated);
    END IF;
END $$;

-- Drop existing function if it exists
DROP FUNCTION IF EXISTS find_matching_donors(TEXT, DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION);

-- Create function to find matching donors
CREATE OR REPLACE FUNCTION find_matching_donors(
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
    last_updated TIMESTAMP WITH TIME ZONE
) AS $$
BEGIN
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
        ul.last_updated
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
END;
$$ LANGUAGE plpgsql SECURITY DEFINER; 