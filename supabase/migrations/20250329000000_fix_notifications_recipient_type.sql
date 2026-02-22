-- Check if recipient_type column exists and add a default value or set nullable
DO $$ 
BEGIN
    -- First check if the column exists
    IF EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_name = 'notifications' 
        AND column_name = 'recipient_type'
    ) THEN
        -- Set default value for existing column
        ALTER TABLE public.notifications 
        ALTER COLUMN recipient_type SET DEFAULT 'user';
    END IF;
END $$;

-- Update the notification functions to include recipient_type
CREATE OR REPLACE FUNCTION public.send_donor_notification(
  donor_id_param UUID,
  title_param TEXT,
  message_param TEXT,
  type_param TEXT,
  data_param JSONB
) RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  donor_user_id UUID;
  notification_id UUID;
BEGIN
  -- Get the user_id from the donor
  SELECT user_id INTO donor_user_id
  FROM public.donors
  WHERE id = donor_id_param;
  
  IF donor_user_id IS NULL THEN
    RAISE EXCEPTION 'User ID not found for donor %', donor_id_param;
  END IF;
  
  -- Insert the notification
  INSERT INTO public.notifications (
    user_id,
    title,
    message,
    type,
    data,
    recipient_type
  ) VALUES (
    donor_user_id,
    title_param,
    message_param,
    type_param,
    data_param,
    'user'  -- Set recipient_type to 'user'
  ) RETURNING id INTO notification_id;
  
  RETURN notification_id;
END;
$$;

-- Update the trigger function to include recipient_type
CREATE OR REPLACE FUNCTION public.notify_donation_scheduled()
RETURNS TRIGGER AS $$
DECLARE
  donor_user_id UUID;
  donor_name TEXT;
  formatted_date TEXT;
  notification_id UUID;
BEGIN
  -- Get donor info
  SELECT d.user_id, CONCAT(d.first_name, ' ', d.last_name) INTO donor_user_id, donor_name
  FROM public.donors d
  WHERE d.id = NEW.donor_id;
  
  IF donor_user_id IS NULL THEN
    RAISE NOTICE 'User ID not found for donor %', NEW.donor_id;
    RETURN NEW;
  END IF;
  
  -- Format the date nicely
  formatted_date := to_char(NEW.scheduled_date::date, 'Mon DD, YYYY') || ' at ' || to_char(NEW.scheduled_time::time, 'HH:MI AM');
  
  -- Insert notification
  INSERT INTO public.notifications (
    user_id,
    title,
    message,
    type,
    data,
    recipient_type
  ) VALUES (
    donor_user_id,
    'Blood Donation Scheduled',
    'Your blood donation has been scheduled for ' || formatted_date,
    'donation_scheduled',
    jsonb_build_object(
      'schedule_id', NEW.id,
      'emergency_request_id', NEW.emergency_request_id,
      'scheduled_date', NEW.scheduled_date,
      'scheduled_time', NEW.scheduled_time,
      'hospital_name', NEW.hospital_name,
      'hospital_address', NEW.hospital_address,
      'patient_name', NEW.patient_name,
      'patient_blood_group', NEW.patient_blood_group,
      'donor_id', NEW.donor_id
    ),
    'user'  -- Set recipient_type to 'user'
  );
  
  RETURN NEW;
END;
$$ LANGUAGE plpgsql; 