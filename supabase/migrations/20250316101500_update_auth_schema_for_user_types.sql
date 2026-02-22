-- Drop existing trigger first
DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
DROP FUNCTION IF EXISTS public.handle_new_user();

-- Create a new trigger function that handles both user types
CREATE OR REPLACE FUNCTION public.handle_new_user() 
RETURNS TRIGGER AS $$
BEGIN
  -- For regular users, store all profile fields
  IF (NEW.raw_user_meta_data->>'user_type' = 'user') THEN
    UPDATE auth.users
    SET raw_user_meta_data = json_build_object(
      'user_type', NEW.raw_user_meta_data->>'user_type',
      'full_name', NEW.raw_user_meta_data->>'full_name',
      'date_of_birth', NEW.raw_user_meta_data->>'date_of_birth',
      'blood_group', NEW.raw_user_meta_data->>'blood_group',
      'contact_number', NEW.raw_user_meta_data->>'contact_number'
    )
    WHERE id = NEW.id;
  -- For blood banks, store only the user type
  ELSIF (NEW.raw_user_meta_data->>'user_type' = 'blood_bank') THEN
    UPDATE auth.users
    SET raw_user_meta_data = json_build_object(
      'user_type', NEW.raw_user_meta_data->>'user_type'
    )
    WHERE id = NEW.id;
  END IF;
  
  RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Create the trigger
CREATE TRIGGER on_auth_user_created
  AFTER INSERT ON auth.users
  FOR EACH ROW
  EXECUTE FUNCTION public.handle_new_user(); 