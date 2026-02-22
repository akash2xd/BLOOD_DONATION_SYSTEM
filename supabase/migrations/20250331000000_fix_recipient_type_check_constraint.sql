-- Examine the current check constraint
DO $$ 
DECLARE
  constraint_name text;
BEGIN
  -- Get the constraint name
  SELECT conname INTO constraint_name
  FROM pg_constraint
  WHERE conrelid = 'public.notifications'::regclass
  AND conname LIKE '%recipient_type_check%';

  -- Drop the existing check constraint
  IF constraint_name IS NOT NULL THEN
    EXECUTE 'ALTER TABLE public.notifications DROP CONSTRAINT ' || constraint_name;
  END IF;
END $$;

-- Add a new check constraint that allows 'user' as a value
ALTER TABLE public.notifications 
ADD CONSTRAINT notifications_recipient_type_check
CHECK (recipient_type IN ('user', 'donor', 'blood_bank', 'requester', 'admin', 'system'));

-- Update the notification functions to handle the check constraint properly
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
    'donor'  -- Changed from 'user' to 'donor' to match the constraint
  ) RETURNING id INTO notification_id;
  
  RETURN notification_id;
END;
$$;

-- Update the trigger function to match the check constraint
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
    'donor'  -- Changed from 'user' to 'donor' to match the constraint
  );
  
  RETURN NEW;
END;
$$ LANGUAGE plpgsql; 