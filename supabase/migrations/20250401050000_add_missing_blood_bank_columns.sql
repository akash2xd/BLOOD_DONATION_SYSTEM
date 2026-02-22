-- Add missing columns to blood_banks table required by the BloodBankForm component

-- Check if columns exist before adding them
DO $$
DECLARE
    column_exists BOOLEAN;
BEGIN
    -- Check for user_id column
    SELECT EXISTS (
        SELECT 1
        FROM information_schema.columns
        WHERE table_schema = 'public'
        AND table_name = 'blood_banks'
        AND column_name = 'user_id'
    ) INTO column_exists;
    
    IF NOT column_exists THEN
        ALTER TABLE public.blood_banks ADD COLUMN user_id UUID REFERENCES auth.users(id);
        RAISE NOTICE 'Added user_id column to blood_banks table';
    END IF;

    -- Check for contact_number column
    SELECT EXISTS (
        SELECT 1
        FROM information_schema.columns
        WHERE table_schema = 'public'
        AND table_name = 'blood_banks'
        AND column_name = 'contact_number'
    ) INTO column_exists;
    
    IF NOT column_exists THEN
        ALTER TABLE public.blood_banks ADD COLUMN contact_number TEXT;
        RAISE NOTICE 'Added contact_number column to blood_banks table';
    END IF;
    
    -- Check for license_number column
    SELECT EXISTS (
        SELECT 1
        FROM information_schema.columns
        WHERE table_schema = 'public'
        AND table_name = 'blood_banks'
        AND column_name = 'license_number'
    ) INTO column_exists;
    
    IF NOT column_exists THEN
        ALTER TABLE public.blood_banks ADD COLUMN license_number TEXT;
        RAISE NOTICE 'Added license_number column to blood_banks table';
    END IF;
    
    -- Check for license_document_url column
    SELECT EXISTS (
        SELECT 1
        FROM information_schema.columns
        WHERE table_schema = 'public'
        AND table_name = 'blood_banks'
        AND column_name = 'license_document_url'
    ) INTO column_exists;
    
    IF NOT column_exists THEN
        ALTER TABLE public.blood_banks ADD COLUMN license_document_url TEXT;
        RAISE NOTICE 'Added license_document_url column to blood_banks table';
    END IF;
    
    -- Check for license_document_path column
    SELECT EXISTS (
        SELECT 1
        FROM information_schema.columns
        WHERE table_schema = 'public'
        AND table_name = 'blood_banks'
        AND column_name = 'license_document_path'
    ) INTO column_exists;
    
    IF NOT column_exists THEN
        ALTER TABLE public.blood_banks ADD COLUMN license_document_path TEXT;
        RAISE NOTICE 'Added license_document_path column to blood_banks table';
    END IF;
    
    -- Check for is_license_verified column
    SELECT EXISTS (
        SELECT 1
        FROM information_schema.columns
        WHERE table_schema = 'public'
        AND table_name = 'blood_banks'
        AND column_name = 'is_license_verified'
    ) INTO column_exists;
    
    IF NOT column_exists THEN
        ALTER TABLE public.blood_banks ADD COLUMN is_license_verified BOOLEAN DEFAULT false;
        RAISE NOTICE 'Added is_license_verified column to blood_banks table';
    END IF;
END $$;

-- Update RLS policies to include new columns
DO $$
BEGIN
    -- Update blood bank management policy to allow users to manage their own blood banks
    DROP POLICY IF EXISTS "Users can manage their own blood banks" ON public.blood_banks;
    
    -- Check if user_id column exists before creating policy that depends on it
    IF EXISTS (
        SELECT 1
        FROM information_schema.columns
        WHERE table_schema = 'public'
        AND table_name = 'blood_banks'
        AND column_name = 'user_id'
    ) THEN
        CREATE POLICY "Users can manage their own blood banks" ON public.blood_banks
            FOR ALL TO authenticated
            USING (user_id = auth.uid())
            WITH CHECK (user_id = auth.uid());
        
        RAISE NOTICE 'Created blood bank management policy';
    END IF;
END $$; 