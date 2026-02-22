-- Fix user_profiles table RLS issues for registration

-- First, ensure the user_profiles table exists
CREATE TABLE IF NOT EXISTS user_profiles (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID UNIQUE REFERENCES auth.users(id) ON DELETE CASCADE NOT NULL,
    full_name VARCHAR(255) NOT NULL,
    blood_group VARCHAR(5) NOT NULL,
    date_of_birth DATE NOT NULL,
    contact_number VARCHAR(20) NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT TIMEZONE('utc'::text, NOW()) NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT TIMEZONE('utc'::text, NOW()) NOT NULL,
    CONSTRAINT user_profiles_blood_group_check CHECK (blood_group IN ('A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-'))
);

-- Create trigger function if it doesn't exist
CREATE OR REPLACE FUNCTION update_user_profiles_updated_at()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at = TIMEZONE('utc'::text, NOW());
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- Create trigger if it doesn't exist
DROP TRIGGER IF EXISTS update_user_profiles_updated_at ON user_profiles;
CREATE TRIGGER update_user_profiles_updated_at
BEFORE UPDATE ON user_profiles
FOR EACH ROW
EXECUTE FUNCTION update_user_profiles_updated_at();

-- Create indices for performance
CREATE INDEX IF NOT EXISTS idx_user_profiles_user_id ON user_profiles(user_id);
CREATE INDEX IF NOT EXISTS idx_user_profiles_blood_group ON user_profiles(blood_group);

-- Enable RLS
ALTER TABLE user_profiles ENABLE ROW LEVEL SECURITY;

-- Drop ALL existing policies first to start fresh
DROP POLICY IF EXISTS "Users can view their own profile" ON user_profiles;
DROP POLICY IF EXISTS "Users can update their own profile" ON user_profiles;
DROP POLICY IF EXISTS "Users can insert their own profile" ON user_profiles;
DROP POLICY IF EXISTS "Public read access" ON user_profiles;
DROP POLICY IF EXISTS "Insert access for authenticated users" ON user_profiles;
DROP POLICY IF EXISTS "Enable read for users based on user_id" ON user_profiles;
DROP POLICY IF EXISTS "Enable insert for authenticated users only" ON user_profiles;
DROP POLICY IF EXISTS "Enable update for users based on user_id" ON user_profiles;

-- Create comprehensive policies that explicitly handle each operation
-- Allow users to view all profiles (needed for donor search functionality)
CREATE POLICY "Enable read access for all authenticated users"
ON user_profiles FOR SELECT
TO authenticated
USING (true);

-- Allow users to update only their own profile
CREATE POLICY "Enable update for users based on user_id"
ON user_profiles FOR UPDATE
TO authenticated
USING (auth.uid() = user_id);

-- THIS IS THE CRITICAL POLICY - Allow authenticated users to create their profile
-- But only if it matches their own user_id
CREATE POLICY "Enable insert for authenticated users only"
ON user_profiles FOR INSERT
TO authenticated
WITH CHECK (auth.uid() = user_id);

-- Create a function to handle secure profile creation
CREATE OR REPLACE FUNCTION create_user_profile(
    p_user_id UUID,
    p_full_name VARCHAR,
    p_blood_group VARCHAR,
    p_date_of_birth DATE,
    p_contact_number VARCHAR
) RETURNS UUID AS $$
DECLARE
    v_id UUID;
BEGIN
    -- Insert the new profile
    INSERT INTO user_profiles (
        user_id,
        full_name,
        blood_group,
        date_of_birth,
        contact_number,
        created_at,
        updated_at
    ) VALUES (
        p_user_id,
        p_full_name,
        p_blood_group,
        p_date_of_birth,
        p_contact_number,
        NOW(),
        NOW()
    ) RETURNING id INTO v_id;
    
    RETURN v_id;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Grant all necessary permissions
GRANT USAGE ON SCHEMA public TO authenticated;
GRANT SELECT, INSERT, UPDATE ON public.user_profiles TO authenticated;
GRANT ALL ON public.user_profiles TO service_role;
GRANT EXECUTE ON FUNCTION create_user_profile TO authenticated; 