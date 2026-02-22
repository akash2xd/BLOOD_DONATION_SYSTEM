-- First, check and fix the donation_schedules table
DO $$ 
BEGIN
    -- Ensure request_id column is renamed to emergency_request_id
    IF EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_name = 'donation_schedules' AND column_name = 'request_id'
    ) THEN
        ALTER TABLE public.donation_schedules RENAME COLUMN request_id TO emergency_request_id;
    END IF;
END $$;

-- Fix issues with the notifications table
DO $$ 
BEGIN
    -- Add recipient_type column if it doesn't exist
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_name = 'notifications' 
        AND column_name = 'recipient_type'
    ) THEN
        ALTER TABLE public.notifications ADD COLUMN recipient_type TEXT DEFAULT 'user';
    END IF;
END $$;

-- Create policy for donation_schedules if it doesn't exist
DO $$ 
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_policy 
        WHERE polrelid = 'public.donation_schedules'::regclass 
        AND polname = 'Users can create donation schedules'
    ) THEN
        CREATE POLICY "Users can create donation schedules" 
        ON public.donation_schedules
        FOR INSERT
        TO authenticated
        WITH CHECK (true);
    END IF;
    
    IF NOT EXISTS (
        SELECT 1 FROM pg_policy 
        WHERE polrelid = 'public.donation_schedules'::regclass 
        AND polname = 'Users can view donation schedules as requester'
    ) THEN
        CREATE POLICY "Users can view donation schedules as requester" 
        ON public.donation_schedules
        FOR SELECT
        TO authenticated
        USING (requester_id = auth.uid());
    END IF;
    
    IF NOT EXISTS (
        SELECT 1 FROM pg_policy 
        WHERE polrelid = 'public.donation_schedules'::regclass 
        AND polname = 'Users can view donation schedules as donor'
    ) THEN
        CREATE POLICY "Users can view donation schedules as donor" 
        ON public.donation_schedules
        FOR SELECT
        TO authenticated
        USING (donor_id IN (SELECT id FROM public.donors WHERE user_id = auth.uid()));
    END IF;
END $$;

-- Make sure RLS is enabled on donation_schedules
ALTER TABLE public.donation_schedules ENABLE ROW LEVEL SECURITY;

-- Fix any existing donation_schedules that might have request_id set instead of emergency_request_id
UPDATE public.donation_schedules
SET emergency_request_id = request_id
WHERE emergency_request_id IS NULL AND request_id IS NOT NULL;

-- Create or replace the scheduler notification function
CREATE OR REPLACE FUNCTION public.notify_donation_scheduled()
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
END;
$$ LANGUAGE plpgsql;

-- Create a trigger for automatic notifications
DROP TRIGGER IF EXISTS donation_scheduled_notification ON public.donation_schedules;
CREATE TRIGGER donation_scheduled_notification
AFTER INSERT ON public.donation_schedules
FOR EACH ROW
WHEN (NEW.status = 'scheduled')
EXECUTE FUNCTION public.notify_donation_scheduled(); 