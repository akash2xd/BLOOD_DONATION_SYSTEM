-- Drop existing policies
DROP POLICY IF EXISTS "Users can create schedules" ON public.donation_schedules;
DROP POLICY IF EXISTS "Users can view their own schedules" ON public.donation_schedules;
DROP POLICY IF EXISTS "Users can update their own schedules" ON public.donation_schedules;
DROP POLICY IF EXISTS "Users can create donation schedules" ON public.donation_schedules;
DROP POLICY IF EXISTS "Users can view their own donation schedules" ON public.donation_schedules;
DROP POLICY IF EXISTS "Users can update their own donation schedules" ON public.donation_schedules;
DROP POLICY IF EXISTS "Users can create new donation schedules" ON public.donation_schedules;
DROP POLICY IF EXISTS "Users can view donation schedules as requester" ON public.donation_schedules;
DROP POLICY IF EXISTS "Users can view donation schedules as donor" ON public.donation_schedules;
DROP POLICY IF EXISTS "Users can update donation schedules as requester" ON public.donation_schedules;

-- Drop and recreate the table to ensure consistent structure
DROP TABLE IF EXISTS public.donation_schedules CASCADE;

-- Create donation_schedules table
CREATE TABLE public.donation_schedules (
    id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL,
    emergency_request_id UUID REFERENCES public.emergency_requests(id) ON DELETE CASCADE NOT NULL,
    donor_id UUID REFERENCES public.donors(id) ON DELETE CASCADE NOT NULL,
    requester_id UUID REFERENCES auth.users(id) ON DELETE CASCADE NOT NULL,
    scheduled_date DATE NOT NULL,
    scheduled_time TIME NOT NULL,
    status TEXT NOT NULL CHECK (status IN ('scheduled', 'completed', 'cancelled', 'rescheduled')),
    hospital_name TEXT,
    hospital_address TEXT,
    patient_name TEXT,
    patient_blood_group TEXT,
    notes TEXT
);

-- Ensure the correct columns exist in the donation_schedules table
DO $$
BEGIN
    -- Add hospital_name column if it doesn't exist
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_name = 'donation_schedules' AND column_name = 'hospital_name'
    ) THEN
        ALTER TABLE public.donation_schedules ADD COLUMN hospital_name TEXT;
    END IF;

    -- Add hospital_address column if it doesn't exist
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_name = 'donation_schedules' AND column_name = 'hospital_address'
    ) THEN
        ALTER TABLE public.donation_schedules ADD COLUMN hospital_address TEXT;
    END IF;

    -- Add patient_name column if it doesn't exist
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_name = 'donation_schedules' AND column_name = 'patient_name'
    ) THEN
        ALTER TABLE public.donation_schedules ADD COLUMN patient_name TEXT;
    END IF;

    -- Add patient_blood_group column if it doesn't exist
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_name = 'donation_schedules' AND column_name = 'patient_blood_group'
    ) THEN
        ALTER TABLE public.donation_schedules ADD COLUMN patient_blood_group TEXT;
    END IF;

    -- Add notes column if it doesn't exist
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_name = 'donation_schedules' AND column_name = 'notes'
    ) THEN
        ALTER TABLE public.donation_schedules ADD COLUMN notes TEXT;
    END IF;

    -- Rename request_id to emergency_request_id if it exists
    IF EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_name = 'donation_schedules' AND column_name = 'request_id'
    ) AND NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_name = 'donation_schedules' AND column_name = 'emergency_request_id'
    ) THEN
        ALTER TABLE public.donation_schedules RENAME COLUMN request_id TO emergency_request_id;
    END IF;

    -- Add requester_id column if it doesn't exist
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_name = 'donation_schedules' AND column_name = 'requester_id'
    ) THEN
        ALTER TABLE public.donation_schedules ADD COLUMN requester_id UUID REFERENCES auth.users(id) ON DELETE CASCADE;
    END IF;
END
$$;

-- Make sure we have the correct indexes
CREATE INDEX IF NOT EXISTS idx_donation_schedules_emergency_request_id 
ON public.donation_schedules(emergency_request_id);

CREATE INDEX IF NOT EXISTS idx_donation_schedules_donor_id 
ON public.donation_schedules(donor_id);

CREATE INDEX IF NOT EXISTS idx_donation_schedules_requester_id 
ON public.donation_schedules(requester_id);

-- Create a trigger function if it doesn't exist
CREATE OR REPLACE FUNCTION public.set_updated_at()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at = now();
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- Remove existing trigger if it exists
DROP TRIGGER IF EXISTS update_donation_schedules_updated_at ON public.donation_schedules;

-- Create the trigger
CREATE TRIGGER update_donation_schedules_updated_at
BEFORE UPDATE ON public.donation_schedules
FOR EACH ROW
EXECUTE FUNCTION public.set_updated_at(); 