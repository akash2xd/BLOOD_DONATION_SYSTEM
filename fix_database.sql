-- Run this script in the Supabase SQL Editor to fix the database schema issues
-- This script fixes the scheduling issues by ensuring the proper columns exist

-- 1. Add recipient_type column to notifications table if it doesn't exist
DO $$ 
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_name = 'notifications' 
        AND column_name = 'recipient_type'
    ) THEN
        ALTER TABLE public.notifications ADD COLUMN recipient_type TEXT DEFAULT 'user';
        
        -- Add index for faster queries
        CREATE INDEX IF NOT EXISTS idx_notifications_recipient_type 
        ON public.notifications(recipient_type);
    END IF;
END $$;

-- 2. Ensure donation_schedules table has the emergency_request_id column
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
    END IF;
    
    -- Add emergency_request_id column if neither exists
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_name = 'donation_schedules' 
        AND (column_name = 'emergency_request_id' OR column_name = 'request_id')
    ) THEN
        ALTER TABLE public.donation_schedules ADD COLUMN emergency_request_id UUID REFERENCES public.emergency_requests(id) ON DELETE CASCADE;
    END IF;
END $$;

-- 3. Ensure donation_schedules has the proper foreign key constraint
DO $$
BEGIN
    -- Check if the foreign key constraint exists for emergency_request_id
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.table_constraints tc
        JOIN information_schema.constraint_column_usage AS ccu USING (constraint_schema, constraint_name)
        WHERE tc.constraint_type = 'FOREIGN KEY' 
        AND tc.table_name = 'donation_schedules'
        AND ccu.table_name = 'emergency_requests'
        AND ccu.column_name = 'id'
    ) THEN
        -- Add the constraint if it doesn't exist
        ALTER TABLE public.donation_schedules 
        ADD CONSTRAINT donation_schedules_emergency_request_id_fkey
        FOREIGN KEY (emergency_request_id) 
        REFERENCES public.emergency_requests(id) ON DELETE CASCADE;
    END IF;
END $$;

-- 4. Enable RLS on donation_schedules
ALTER TABLE public.donation_schedules ENABLE ROW LEVEL SECURITY;

-- 5. Create policies for donation_schedules if they don't exist
DO $$ 
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_policy 
        WHERE polrelid = 'public.donation_schedules'::regclass 
        AND polname = 'Users can create donation schedules'
    ) THEN
        CREATE POLICY "Users can create donation schedules" 
        ON public.donation_schedules FOR INSERT TO authenticated
        WITH CHECK (true);
    END IF;
    
    IF NOT EXISTS (
        SELECT 1 FROM pg_policy 
        WHERE polrelid = 'public.donation_schedules'::regclass 
        AND polname = 'Users can view donation schedules as requester'
    ) THEN
        CREATE POLICY "Users can view donation schedules as requester" 
        ON public.donation_schedules FOR SELECT TO authenticated
        USING (requester_id = auth.uid());
    END IF;
    
    IF NOT EXISTS (
        SELECT 1 FROM pg_policy 
        WHERE polrelid = 'public.donation_schedules'::regclass 
        AND polname = 'Users can view donation schedules as donor'
    ) THEN
        CREATE POLICY "Users can view donation schedules as donor" 
        ON public.donation_schedules FOR SELECT TO authenticated
        USING (donor_id IN (SELECT id FROM public.donors WHERE user_id = auth.uid()));
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_policy 
        WHERE polrelid = 'public.donation_schedules'::regclass 
        AND polname = 'Users can update donation schedules as requester'
    ) THEN
        CREATE POLICY "Users can update donation schedules as requester" 
        ON public.donation_schedules FOR UPDATE TO authenticated
        USING (requester_id = auth.uid())
        WITH CHECK (requester_id = auth.uid());
    END IF;
END $$;

-- 6. Create the trigger function for automatic notifications if it doesn't exist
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

-- Success message
DO $$
BEGIN
    RAISE NOTICE 'Database schema has been successfully updated to fix scheduling issues!';
END $$; 