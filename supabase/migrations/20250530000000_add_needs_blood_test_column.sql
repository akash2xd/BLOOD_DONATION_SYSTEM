-- Migration to add needs_blood_test column to hospital_donations table

-- Check if hospital_donations table has needs_blood_test column
DO $$
DECLARE
    has_needs_blood_test BOOLEAN;
BEGIN
    SELECT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'hospital_donations' 
        AND column_name = 'needs_blood_test'
    ) INTO has_needs_blood_test;
    
    IF NOT has_needs_blood_test THEN
        RAISE NOTICE 'Adding needs_blood_test column to hospital_donations table';
        ALTER TABLE public.hospital_donations ADD COLUMN needs_blood_test BOOLEAN DEFAULT FALSE;
        
        -- Update existing records where blood_group_after_test is null
        UPDATE public.hospital_donations
        SET needs_blood_test = TRUE
        WHERE blood_group_after_test IS NULL AND status = 'completed';
    ELSE
        RAISE NOTICE 'needs_blood_test column already exists in hospital_donations table';
    END IF;
END $$;

-- Check if donors table has needs_blood_test column
DO $$
DECLARE
    has_needs_blood_test BOOLEAN;
BEGIN
    SELECT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'donors' 
        AND column_name = 'needs_blood_test'
    ) INTO has_needs_blood_test;
    
    IF NOT has_needs_blood_test THEN
        RAISE NOTICE 'Adding needs_blood_test column to donors table';
        ALTER TABLE public.donors ADD COLUMN needs_blood_test BOOLEAN DEFAULT FALSE;
        
        -- Update existing records where blood_type is null or 'Unknown'
        UPDATE public.donors
        SET needs_blood_test = TRUE
        WHERE blood_type IS NULL OR blood_type = 'Unknown';
    ELSE
        RAISE NOTICE 'needs_blood_test column already exists in donors table';
    END IF;
END $$;

-- Ensure proper defaults for existing hospital donations
UPDATE public.hospital_donations
SET blood_group_before_test = donors.blood_type
FROM public.donors
WHERE hospital_donations.donor_id = donors.id
AND hospital_donations.blood_group_before_test IS NULL;

-- Update the verification function to handle needs_blood_test properly
CREATE OR REPLACE FUNCTION handle_blood_test_on_donor_registration()
RETURNS TRIGGER AS $$
BEGIN
    -- If the donor needs a blood test, set the needs_blood_test field
    IF NEW.blood_type IS NULL OR NEW.blood_type = 'Unknown' THEN
        NEW.needs_blood_test := TRUE;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- Create the trigger if it doesn't exist
DO $$
BEGIN
    -- Drop the trigger if it already exists
    DROP TRIGGER IF EXISTS check_blood_test_on_insert ON public.donors;
    
    -- Create the trigger
    CREATE TRIGGER check_blood_test_on_insert
    BEFORE INSERT ON public.donors
    FOR EACH ROW
    EXECUTE FUNCTION handle_blood_test_on_donor_registration();
    
    RAISE NOTICE 'Created trigger for handling blood test needs on donor registration';
END $$; 