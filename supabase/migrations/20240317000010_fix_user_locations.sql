-- Drop existing policies first
DROP POLICY IF EXISTS "Enable read access for authenticated users" ON user_locations;
DROP POLICY IF EXISTS "Enable insert for authenticated users" ON user_locations;
DROP POLICY IF EXISTS "Enable update for users based on user_id" ON user_locations;

-- Drop existing functions that depend on user_locations
DROP FUNCTION IF EXISTS find_matching_donors(text, double precision, double precision, double precision);

-- Drop existing triggers that depend on user_locations
DO $$
DECLARE
    trigger_rec RECORD;
BEGIN
    FOR trigger_rec IN (
        SELECT tgname 
        FROM pg_trigger 
        WHERE tgrelid = 'user_locations'::regclass
    ) LOOP
        EXECUTE 'DROP TRIGGER IF EXISTS ' || trigger_rec.tgname || ' ON user_locations';
    END LOOP;
END $$;

-- Add missing columns if they don't exist
DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 
        FROM information_schema.columns 
        WHERE table_name = 'user_locations' 
        AND column_name = 'created_at'
    ) THEN
        ALTER TABLE user_locations 
        ADD COLUMN created_at TIMESTAMP WITH TIME ZONE DEFAULT TIMEZONE('utc'::text, NOW()) NOT NULL;
    END IF;

    IF NOT EXISTS (
        SELECT 1 
        FROM information_schema.columns 
        WHERE table_name = 'user_locations' 
        AND column_name = 'updated_at'
    ) THEN
        ALTER TABLE user_locations 
        ADD COLUMN updated_at TIMESTAMP WITH TIME ZONE DEFAULT TIMEZONE('utc'::text, NOW()) NOT NULL;
    END IF;
END $$;

-- Now we can safely alter the table
ALTER TABLE user_locations 
    DROP CONSTRAINT IF EXISTS user_locations_user_id_key,
    ADD CONSTRAINT user_locations_user_id_key UNIQUE (user_id);

-- Add back the foreign key constraint if it doesn't exist
DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM information_schema.table_constraints
        WHERE constraint_name = 'user_locations_user_id_fkey'
        AND table_name = 'user_locations'
    ) THEN
        ALTER TABLE user_locations
        ADD CONSTRAINT user_locations_user_id_fkey 
        FOREIGN KEY (user_id) 
        REFERENCES auth.users(id);
    END IF;
END $$;

-- Enable RLS
ALTER TABLE user_locations ENABLE ROW LEVEL SECURITY;

-- Create policies
CREATE POLICY "Enable read access for authenticated users"
    ON user_locations FOR SELECT
    TO authenticated
    USING (true);

CREATE POLICY "Enable insert for authenticated users"
    ON user_locations FOR INSERT
    TO authenticated
    WITH CHECK (auth.uid() = user_id);

CREATE POLICY "Enable update for users based on user_id"
    ON user_locations FOR UPDATE
    TO authenticated
    USING (auth.uid() = user_id)
    WITH CHECK (auth.uid() = user_id);

-- Recreate the find_matching_donors function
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

-- Now insert the test data
DO $$
DECLARE
    v_user_id UUID;
BEGIN
    -- Get any existing user ID
    SELECT id INTO v_user_id
    FROM auth.users
    LIMIT 1;

    -- Insert into profiles if user exists
    IF v_user_id IS NOT NULL THEN
        -- Insert or update profile
        INSERT INTO profiles (id, full_name, blood_type)
        VALUES (v_user_id, 'Test User', 'A-')
        ON CONFLICT (id) DO UPDATE 
        SET full_name = 'Test User',
            blood_type = 'A-';

        -- Insert or update location
        INSERT INTO user_locations (user_id, blood_type, latitude, longitude, is_available)
        VALUES (v_user_id, 'A-', 22.480174, 88.333638, true)
        ON CONFLICT (user_id) DO UPDATE 
        SET blood_type = 'A-',
            latitude = 22.480174,
            longitude = 88.333638,
            is_available = true;
    END IF;
END $$;

-- Verify the data
SELECT 
    p.full_name,
    p.blood_type as profile_blood_type,
    ul.blood_type as location_blood_type,
    ul.latitude,
    ul.longitude,
    ul.is_available
FROM profiles p
JOIN user_locations ul ON ul.user_id = p.id;

-- Test the function
SELECT find_matching_donors('A-', 22.480174, 88.333638, 10); 