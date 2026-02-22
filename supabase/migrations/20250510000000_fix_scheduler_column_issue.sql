-- Fix the notifications table to add recipient_type column
DO $$ 
BEGIN
    -- Add recipient_type column if it doesn't exist
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_name = 'notifications' 
        AND column_name = 'recipient_type'
    ) THEN
        ALTER TABLE public.notifications ADD COLUMN recipient_type TEXT DEFAULT 'user';
        RAISE NOTICE 'Added recipient_type column to notifications table';
    END IF;
END $$;

-- Create donation scheduled trigger for automatic notifications
CREATE OR REPLACE FUNCTION public.handle_new_donation_schedule()
RETURNS TRIGGER AS $$
DECLARE
  donor_user_id UUID;
  donor_name TEXT;
  formatted_date TEXT;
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
      'donor_id', NEW.donor_id,
      'recipient_info', 'donor'
    ),
    'donor'
  );
  
  RETURN NEW;
EXCEPTION
  WHEN OTHERS THEN
    RAISE NOTICE 'Error in trigger function: %', SQLERRM;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- Create a trigger for automatic notifications
DROP TRIGGER IF EXISTS donation_scheduled_notification ON public.donation_schedules;
CREATE TRIGGER donation_scheduled_notification
AFTER INSERT ON public.donation_schedules
FOR EACH ROW
WHEN (NEW.status = 'scheduled')
EXECUTE FUNCTION public.handle_new_donation_schedule(); 