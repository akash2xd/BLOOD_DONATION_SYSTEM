-- Fix donation_schedules table structure and policies
BEGIN;

-- Ensure the donation_schedules table has the right structure
DO $$ 
BEGIN
    -- Rename request_id to emergency_request_id if request_id exists but emergency_request_id doesn't
    IF EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_name = 'donation_schedules' 
        AND column_name = 'request_id'
    ) AND NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_name = 'donation_schedules' 
        AND column_name = 'emergency_request_id'
    ) THEN
        ALTER TABLE public.donation_schedules RENAME COLUMN request_id TO emergency_request_id;
        RAISE NOTICE 'Renamed request_id to emergency_request_id in donation_schedules table';
    END IF;
    
    -- Add emergency_request_id column if neither exists
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_name = 'donation_schedules' 
        AND (column_name = 'emergency_request_id' OR column_name = 'request_id')
    ) THEN
        ALTER TABLE public.donation_schedules ADD COLUMN emergency_request_id UUID REFERENCES public.emergency_requests(id) ON DELETE CASCADE;
        RAISE NOTICE 'Added emergency_request_id column to donation_schedules table';
    END IF;

    -- Ensure requester_id column exists
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_name = 'donation_schedules' 
        AND column_name = 'requester_id'
    ) THEN
        ALTER TABLE public.donation_schedules ADD COLUMN requester_id UUID REFERENCES auth.users(id) ON DELETE CASCADE;
        RAISE NOTICE 'Added requester_id column to donation_schedules table';
    END IF;
    
    -- Ensure notes column exists
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_name = 'donation_schedules' 
        AND column_name = 'notes'
    ) THEN
        ALTER TABLE public.donation_schedules ADD COLUMN notes TEXT;
        RAISE NOTICE 'Added notes column to donation_schedules table';
    END IF;
END $$;

-- Create indexes for better performance if they don't exist
DO $$ 
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_indexes 
        WHERE tablename = 'donation_schedules' 
        AND indexname = 'idx_donation_schedules_emergency_request_id'
    ) THEN
        CREATE INDEX idx_donation_schedules_emergency_request_id 
        ON public.donation_schedules(emergency_request_id);
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_indexes 
        WHERE tablename = 'donation_schedules' 
        AND indexname = 'idx_donation_schedules_donor_id'
    ) THEN
        CREATE INDEX idx_donation_schedules_donor_id 
        ON public.donation_schedules(donor_id);
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_indexes 
        WHERE tablename = 'donation_schedules' 
        AND indexname = 'idx_donation_schedules_requester_id'
    ) THEN
        CREATE INDEX idx_donation_schedules_requester_id 
        ON public.donation_schedules(requester_id);
    END IF;
END $$;

-- Ensure RLS is enabled on donation_schedules
ALTER TABLE public.donation_schedules ENABLE ROW LEVEL SECURITY;

-- Create necessary policies for donation_schedules
DO $$ 
BEGIN
    -- Create policy for inserting schedules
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
    
    -- Create policy for viewing schedules as requester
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
    
    -- Create policy for viewing schedules as donor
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
    
    -- Create policy for updating schedules as requester
    IF NOT EXISTS (
        SELECT 1 FROM pg_policy 
        WHERE polrelid = 'public.donation_schedules'::regclass 
        AND polname = 'Users can update donation schedules as requester'
    ) THEN
        CREATE POLICY "Users can update donation schedules as requester" 
        ON public.donation_schedules
        FOR UPDATE
        TO authenticated
        USING (requester_id = auth.uid())
        WITH CHECK (requester_id = auth.uid());
    END IF;
END $$;

-- Create trigger function for automatic notifications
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
  BEGIN
    -- Try with recipient_type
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
  EXCEPTION
    WHEN undefined_column THEN
      -- If recipient_type column doesn't exist, try without it
      INSERT INTO public.notifications (
        user_id,
        title,
        message,
        type,
        data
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
        )
      );
  END;
  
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

COMMIT; 