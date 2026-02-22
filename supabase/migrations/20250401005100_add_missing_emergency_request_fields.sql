-- Add missing columns to emergency_requests table
DO $$
BEGIN
    -- Check if the 'contact_number' column exists
    IF NOT EXISTS (
        SELECT 1 
        FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'emergency_requests' 
        AND column_name = 'contact_number'
    ) THEN
        ALTER TABLE public.emergency_requests 
        ADD COLUMN contact_number TEXT;
    END IF;

    -- Check if the 'patient_name' column exists
    IF NOT EXISTS (
        SELECT 1 
        FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'emergency_requests' 
        AND column_name = 'patient_name'
    ) THEN
        ALTER TABLE public.emergency_requests 
        ADD COLUMN patient_name TEXT;
    END IF;

    -- Check if the 'units_required' column exists
    IF NOT EXISTS (
        SELECT 1 
        FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'emergency_requests' 
        AND column_name = 'units_required'
    ) THEN
        ALTER TABLE public.emergency_requests 
        ADD COLUMN units_required TEXT;
    END IF;

    -- Check if the 'hospital_name' column exists
    IF NOT EXISTS (
        SELECT 1 
        FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'emergency_requests' 
        AND column_name = 'hospital_name'
    ) THEN
        ALTER TABLE public.emergency_requests 
        ADD COLUMN hospital_name TEXT;
    END IF;

    -- Check if the 'hospital_address' column exists
    IF NOT EXISTS (
        SELECT 1 
        FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'emergency_requests' 
        AND column_name = 'hospital_address'
    ) THEN
        ALTER TABLE public.emergency_requests 
        ADD COLUMN hospital_address TEXT;
    END IF;

    -- Check if the 'contact_person' column exists
    IF NOT EXISTS (
        SELECT 1 
        FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'emergency_requests' 
        AND column_name = 'contact_person'
    ) THEN
        ALTER TABLE public.emergency_requests 
        ADD COLUMN contact_person TEXT;
    END IF;

    -- Check if the 'urgency_level' column exists
    IF NOT EXISTS (
        SELECT 1 
        FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'emergency_requests' 
        AND column_name = 'urgency_level'
    ) THEN
        ALTER TABLE public.emergency_requests 
        ADD COLUMN urgency_level TEXT DEFAULT 'urgent';
    END IF;

    -- Check if the 'notes' column exists
    IF NOT EXISTS (
        SELECT 1 
        FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'emergency_requests' 
        AND column_name = 'notes'
    ) THEN
        ALTER TABLE public.emergency_requests 
        ADD COLUMN notes TEXT;
    END IF;

    RAISE NOTICE 'Successfully added missing columns to emergency_requests table';
EXCEPTION
    WHEN OTHERS THEN
        RAISE NOTICE 'Error adding columns to emergency_requests: %', SQLERRM;
END;
$$; 