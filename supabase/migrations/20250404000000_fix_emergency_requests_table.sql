-- Ensure emergency_requests table has all required columns

-- Add missing fields if they don't exist
DO $$
BEGIN
    -- Check and add contact_number column
    IF NOT EXISTS (
        SELECT 1 
        FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'emergency_requests' 
        AND column_name = 'contact_number'
    ) THEN
        ALTER TABLE public.emergency_requests ADD COLUMN contact_number TEXT;
        RAISE NOTICE 'Added contact_number column to emergency_requests table';
    END IF;

    -- Check and add patient_name column
    IF NOT EXISTS (
        SELECT 1 
        FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'emergency_requests' 
        AND column_name = 'patient_name'
    ) THEN
        ALTER TABLE public.emergency_requests ADD COLUMN patient_name TEXT;
        RAISE NOTICE 'Added patient_name column to emergency_requests table';
    END IF;

    -- Check and add units_required column
    IF NOT EXISTS (
        SELECT 1 
        FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'emergency_requests' 
        AND column_name = 'units_required'
    ) THEN
        ALTER TABLE public.emergency_requests ADD COLUMN units_required INTEGER;
        RAISE NOTICE 'Added units_required column to emergency_requests table';
    END IF;

    -- Check and add hospital_name column
    IF NOT EXISTS (
        SELECT 1 
        FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'emergency_requests' 
        AND column_name = 'hospital_name'
    ) THEN
        ALTER TABLE public.emergency_requests ADD COLUMN hospital_name TEXT;
        RAISE NOTICE 'Added hospital_name column to emergency_requests table';
    END IF;

    -- Check and add hospital_address column
    IF NOT EXISTS (
        SELECT 1 
        FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'emergency_requests' 
        AND column_name = 'hospital_address'
    ) THEN
        ALTER TABLE public.emergency_requests ADD COLUMN hospital_address TEXT;
        RAISE NOTICE 'Added hospital_address column to emergency_requests table';
    END IF;

    -- Check and add contact_person column
    IF NOT EXISTS (
        SELECT 1 
        FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'emergency_requests' 
        AND column_name = 'contact_person'
    ) THEN
        ALTER TABLE public.emergency_requests ADD COLUMN contact_person TEXT;
        RAISE NOTICE 'Added contact_person column to emergency_requests table';
    END IF;

    -- Check and add urgency_level column
    IF NOT EXISTS (
        SELECT 1 
        FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'emergency_requests' 
        AND column_name = 'urgency_level'
    ) THEN
        ALTER TABLE public.emergency_requests ADD COLUMN urgency_level TEXT DEFAULT 'urgent';
        RAISE NOTICE 'Added urgency_level column to emergency_requests table';
    END IF;

    -- Check and add notes column
    IF NOT EXISTS (
        SELECT 1 
        FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'emergency_requests' 
        AND column_name = 'notes'
    ) THEN
        ALTER TABLE public.emergency_requests ADD COLUMN notes TEXT;
        RAISE NOTICE 'Added notes column to emergency_requests table';
    END IF;
END;
$$;

-- Add the emergency_requests table to supabase_realtime for better real-time updates
ALTER PUBLICATION supabase_realtime ADD TABLE emergency_requests; 