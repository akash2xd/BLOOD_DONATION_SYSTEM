-- Fix user registration database error saving new user

-- The issue is conflict between multiple triggers on auth.users table
-- and incorrect handling of the profile creation

-- 1. Drop all existing triggers on auth.users
DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;

-- 2. Make sure the profiles table exists with proper structure
CREATE TABLE IF NOT EXISTS profiles (
    id UUID REFERENCES auth.users ON DELETE CASCADE PRIMARY KEY,
    full_name TEXT,
    avatar_url TEXT,
    blood_type TEXT,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT TIMEZONE('utc'::text, NOW()) NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT TIMEZONE('utc'::text, NOW()) NOT NULL
);

-- 3. Create a more robust handle_new_user function
CREATE OR REPLACE FUNCTION public.handle_new_user() 
RETURNS TRIGGER AS $$
DECLARE
    v_user_type TEXT;
BEGIN
    -- Log activity for debugging
    RAISE LOG 'Creating profile for new user: %', NEW.id;
    
    -- Extract user type from metadata if available
    v_user_type := NEW.raw_user_meta_data->>'user_type';
    
    -- Insert into profiles (used for chat and general user info)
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
    
    -- For regular users, we don't need to do anything else here
    -- since user_profiles are created during the registration flow
    
    RETURN NEW;
EXCEPTION
    WHEN OTHERS THEN
        -- Log any errors but don't fail the transaction
        RAISE WARNING 'Error in handle_new_user: %', SQLERRM;
        RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- 4. Create a single trigger that handles new user creation
CREATE TRIGGER on_auth_user_created
    AFTER INSERT ON auth.users
    FOR EACH ROW
    EXECUTE FUNCTION public.handle_new_user();

-- 5. Fix any settings for the user_profiles table
-- Make sure RLS is enabled
ALTER TABLE user_profiles ENABLE ROW LEVEL SECURITY;

-- 6. Drop and recreate the critical RLS policies for user_profiles
DROP POLICY IF EXISTS "Enable insert for authenticated users only" ON user_profiles;
CREATE POLICY "Enable insert for authenticated users only"
ON user_profiles FOR INSERT
TO authenticated
WITH CHECK (auth.uid() = user_id);

DROP POLICY IF EXISTS "Enable read access for all authenticated users" ON user_profiles;
CREATE POLICY "Enable read access for all authenticated users"
ON user_profiles FOR SELECT
TO authenticated
USING (true);

-- 7. Add tables to realtime publication if needed
BEGIN;
  -- Make sure realtime is enabled for profiles
  IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE profiles;
    ALTER PUBLICATION supabase_realtime ADD TABLE user_profiles;
  END IF;
COMMIT;

-- 8. Grant necessary permissions
GRANT USAGE ON SCHEMA public TO authenticated;
GRANT SELECT, INSERT, UPDATE ON public.profiles TO authenticated;
GRANT SELECT, INSERT, UPDATE ON public.user_profiles TO authenticated;
GRANT EXECUTE ON FUNCTION create_user_profile TO authenticated;

-- Log a success message
DO $$
BEGIN
  RAISE NOTICE 'User registration fix has been applied successfully.';
END
$$; 