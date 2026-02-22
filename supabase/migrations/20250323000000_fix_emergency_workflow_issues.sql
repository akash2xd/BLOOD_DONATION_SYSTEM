-- This migration fixes various issues with the emergency donation workflow

-- 1. Ensure emergency_requests has the right status constraint
ALTER TABLE public.emergency_requests DROP CONSTRAINT IF EXISTS emergency_requests_status_check;
ALTER TABLE public.emergency_requests ADD CONSTRAINT emergency_requests_status_check 
CHECK (status IN ('pending', 'in_progress', 'fulfilled', 'cancelled'));

-- 2. Ensure emergency_requests has accepted_donor_id column
DO $$ 
BEGIN
    -- Add accepted_donor_id column if it doesn't exist
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_name = 'emergency_requests' 
        AND column_name = 'accepted_donor_id'
    ) THEN
        ALTER TABLE public.emergency_requests ADD COLUMN accepted_donor_id UUID REFERENCES public.profiles(id);
    END IF;
END $$;

-- 3. Ensure donor_responses has the required columns
DO $$ 
BEGIN
    -- Add accepted_at column if it doesn't exist
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_name = 'donor_responses' 
        AND column_name = 'accepted_at'
    ) THEN
        ALTER TABLE public.donor_responses ADD COLUMN accepted_at TIMESTAMP WITH TIME ZONE;
    END IF;

    -- Add rejected_at column if it doesn't exist
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_name = 'donor_responses' 
        AND column_name = 'rejected_at'
    ) THEN
        ALTER TABLE public.donor_responses ADD COLUMN rejected_at TIMESTAMP WITH TIME ZONE;
    END IF;
END $$;

-- 4. Ensure donor_responses has the right status constraint
ALTER TABLE public.donor_responses DROP CONSTRAINT IF EXISTS donor_responses_status_check;
ALTER TABLE public.donor_responses ADD CONSTRAINT donor_responses_status_check 
CHECK (status IN ('pending', 'accepted', 'rejected'));

-- 5. Fix RLS policies to allow proper updating of emergency_requests
DROP POLICY IF EXISTS "Users can update emergency requests" ON public.emergency_requests;
DROP POLICY IF EXISTS "Users can update their own emergency requests" ON public.emergency_requests;

-- Create a new policy allowing both request owners and potential donors to update the emergency request
CREATE POLICY "Emergency requests update policy"
    ON public.emergency_requests
    FOR UPDATE
    TO authenticated
    USING (TRUE)
    WITH CHECK (TRUE);

-- 6. Fix RLS policies to allow proper updating of donor_responses
DROP POLICY IF EXISTS "Users can update donor responses" ON public.donor_responses;
DROP POLICY IF EXISTS "Users can update their own donor responses" ON public.donor_responses;

-- Create a new policy allowing both request owners and donors to update donor responses
CREATE POLICY "Donor responses update policy"
    ON public.donor_responses
    FOR UPDATE
    TO authenticated
    USING (TRUE)
    WITH CHECK (TRUE); 