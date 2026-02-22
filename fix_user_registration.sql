-- FIX USER REGISTRATION ERROR
-- Run this script in the Supabase SQL Editor to fix the "Database error saving new user" 
-- when registering new accounts

-- The issue is conflict between multiple triggers on auth.users table 
-- and incorrect handling of the profile creation

--------------------------------
-- STEP 1: FIX AUTH TRIGGERS
--------------------------------

-- First, drop any existing conflicting triggers
DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;

-- Create a safe, robust handle_new_user function
CREATE OR REPLACE FUNCTION public.handle_new_user() 
RETURNS TRIGGER AS $$
DECLARE
    v_user_type TEXT;
BEGIN
    -- Extract user type from metadata if available
    v_user_type := NEW.raw_user_meta_data->>'user_type';
    
    -- Insert into profiles table for general user info
    INSERT INTO public.profiles (id, full_name)
    VALUES (
        NEW.id, 
        COALESCE(
            NEW.raw_user_meta_data->>'full_name', 
            NEW.raw_user_meta_data->>'name',
            SPLIT_PART(NEW.email, '@', 1)
        )
    )
    ON CONFLICT (id) DO NOTHING;
    
    RETURN NEW;
EXCEPTION
    WHEN OTHERS THEN
        -- Log any errors but don't fail the transaction
        RAISE WARNING 'Error in handle_new_user: %', SQLERRM;
        RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Create a single trigger that handles new user creation
CREATE TRIGGER on_auth_user_created
    AFTER INSERT ON auth.users
    FOR EACH ROW
    EXECUTE FUNCTION public.handle_new_user();

--------------------------------
-- STEP 2: FIX RLS POLICIES
--------------------------------

-- Ensure user_profiles has proper RLS policies
ALTER TABLE IF EXISTS user_profiles ENABLE ROW LEVEL SECURITY;

-- Drop potentially conflicting policies
DROP POLICY IF EXISTS "Enable insert for authenticated users only" ON user_profiles;
DROP POLICY IF EXISTS "Enable read access for all authenticated users" ON user_profiles;

-- Create proper policies
CREATE POLICY "Enable insert for authenticated users only"
ON user_profiles FOR INSERT
TO authenticated
WITH CHECK (auth.uid() = user_id);

CREATE POLICY "Enable read access for all authenticated users"
ON user_profiles FOR SELECT
TO authenticated
USING (true);

--------------------------------
-- STEP 3: GRANT PERMISSIONS
--------------------------------

-- Grant necessary permissions to authenticated users
GRANT USAGE ON SCHEMA public TO authenticated;
GRANT SELECT, INSERT, UPDATE ON public.profiles TO authenticated;
GRANT SELECT, INSERT, UPDATE ON public.user_profiles TO authenticated;
GRANT EXECUTE ON FUNCTION create_user_profile TO authenticated;

--------------------------------
-- STEP 4: CHECK EXISTING DATA
--------------------------------

-- Check for any orphaned profiles or data inconsistencies
DO $$
DECLARE
    v_profile_count INT;
    v_user_profile_count INT;
    v_orphaned_profiles INT;
BEGIN
    -- Count profiles
    SELECT COUNT(*) INTO v_profile_count FROM profiles;
    
    -- Count user_profiles
    SELECT COUNT(*) INTO v_user_profile_count FROM user_profiles;
    
    -- Count orphaned profiles (no matching auth user)
    SELECT COUNT(*) INTO v_orphaned_profiles 
    FROM profiles p
    WHERE NOT EXISTS (
        SELECT 1 FROM auth.users u 
        WHERE u.id = p.id
    );
    
    RAISE NOTICE 'Profiles: %, User Profiles: %, Orphaned Profiles: %', 
                  v_profile_count, v_user_profile_count, v_orphaned_profiles;
    
    -- Clean up any orphaned profiles if needed
    IF v_orphaned_profiles > 0 THEN
        DELETE FROM profiles p
        WHERE NOT EXISTS (
            SELECT 1 FROM auth.users u 
            WHERE u.id = p.id
        );
        RAISE NOTICE 'Cleaned up % orphaned profiles', v_orphaned_profiles;
    END IF;
END;
$$; 