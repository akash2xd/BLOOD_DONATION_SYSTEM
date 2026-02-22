-- Create profiles table if it doesn't exist
CREATE TABLE IF NOT EXISTS profiles (
    id UUID REFERENCES auth.users ON DELETE CASCADE PRIMARY KEY,
    full_name TEXT,
    avatar_url TEXT,
    blood_type TEXT,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT TIMEZONE('utc'::text, NOW()) NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT TIMEZONE('utc'::text, NOW()) NOT NULL
);

-- Enable RLS
ALTER TABLE profiles ENABLE ROW LEVEL SECURITY;

-- Drop existing policies if they exist
DROP POLICY IF EXISTS "Users can view all profiles" ON profiles;
DROP POLICY IF EXISTS "Users can update their own profile" ON profiles;

-- Create policies
CREATE POLICY "Users can view all profiles"
    ON profiles FOR SELECT
    TO authenticated
    USING (true);

CREATE POLICY "Users can update their own profile"
    ON profiles FOR UPDATE
    TO authenticated
    USING (auth.uid() = id)
    WITH CHECK (auth.uid() = id);

-- Drop existing trigger if it exists
DROP TRIGGER IF EXISTS update_profiles_updated_at ON profiles;

-- Create or replace the update_updated_at_column function
CREATE OR REPLACE FUNCTION update_updated_at_column()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at = TIMEZONE('utc'::text, NOW());
    RETURN NEW;
END;
$$ language 'plpgsql';

-- Create trigger for updated_at
CREATE TRIGGER update_profiles_updated_at
    BEFORE UPDATE ON profiles
    FOR EACH ROW
    EXECUTE FUNCTION update_updated_at_column();

-- Drop and recreate the find_matching_donors function
DROP FUNCTION IF EXISTS find_matching_donors(text, double precision, double precision, double precision);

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
                'distance', 0,
                'user_name', COALESCE(p.full_name, 'Anonymous User'),
                'user_avatar', p.avatar_url
            )
        )
        FROM user_locations ul
        LEFT JOIN profiles p ON p.id = ul.user_id
        WHERE ul.blood_type = p_blood_type
        AND ul.is_available = true
        LIMIT 50
    );
END;
$$ LANGUAGE plpgsql; 