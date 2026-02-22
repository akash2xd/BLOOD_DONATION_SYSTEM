-- Add profile fields to auth.users
ALTER TABLE auth.users 
ADD COLUMN IF NOT EXISTS raw_user_meta_data jsonb;

-- Create a trigger to store additional registration data
CREATE OR REPLACE FUNCTION public.handle_new_user() 
RETURNS TRIGGER AS $$
BEGIN
  UPDATE auth.users
  SET raw_user_meta_data = json_build_object(
    'full_name', NEW.raw_user_meta_data->>'full_name',
    'date_of_birth', NEW.raw_user_meta_data->>'date_of_birth',
    'blood_group', NEW.raw_user_meta_data->>'blood_group',
    'contact_number', NEW.raw_user_meta_data->>'contact_number'
  )
  WHERE id = NEW.id;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Create the trigger
DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created
  AFTER INSERT ON auth.users
  FOR EACH ROW
  EXECUTE FUNCTION public.handle_new_user(); 