-- Comprehensive fix for blood_banks table to support all required fields and RLS policies

-- First, make sure all columns exist in the blood_banks table
DO $$
DECLARE
    column_exists BOOLEAN;
BEGIN
    -- Add required columns if they don't exist
    
    -- Check for latitude/longitude columns
    SELECT EXISTS (
        SELECT 1
        FROM information_schema.columns
        WHERE table_schema = 'public'
        AND table_name = 'blood_banks'
        AND column_name = 'latitude'
    ) INTO column_exists;
    
    IF NOT column_exists THEN
        ALTER TABLE public.blood_banks ADD COLUMN latitude DOUBLE PRECISION DEFAULT 0;
        ALTER TABLE public.blood_banks ADD COLUMN longitude DOUBLE PRECISION DEFAULT 0;
        RAISE NOTICE 'Added latitude/longitude columns to blood_banks table';
    END IF;
    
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

-- Explicitly create necessary roles if they don't exist
DO $$
BEGIN
    -- Make latitude/longitude NOT NULL constraints nullable to avoid insertion errors
    ALTER TABLE public.blood_banks ALTER COLUMN latitude DROP NOT NULL;
    ALTER TABLE public.blood_banks ALTER COLUMN longitude DROP NOT NULL;
    RAISE NOTICE 'Modified latitude/longitude constraints to be nullable';
END $$;

-- Fix RLS policies
ALTER TABLE public.blood_banks DISABLE ROW LEVEL SECURITY;

-- Completely rebuild RLS policies for blood_banks
DO $$
BEGIN
    -- Drop all existing policies
    DROP POLICY IF EXISTS "Anyone can view blood banks" ON public.blood_banks;
    DROP POLICY IF EXISTS "Users can manage their own blood banks" ON public.blood_banks;
    DROP POLICY IF EXISTS "Allow authenticated users to create blood banks" ON public.blood_banks;
    
    RAISE NOTICE 'Dropped existing policies on blood_banks table';
END $$;

-- Re-enable RLS with fresh policies
ALTER TABLE public.blood_banks ENABLE ROW LEVEL SECURITY;

-- Create view policy
DO $$
BEGIN
    CREATE POLICY "Anyone can view blood banks" 
    ON public.blood_banks 
    FOR SELECT 
    TO authenticated 
    USING (true);
    
    RAISE NOTICE 'Created view policy for blood_banks';
END $$;

-- Create insert policy
DO $$
BEGIN
    CREATE POLICY "Anyone can create blood banks" 
    ON public.blood_banks 
    FOR INSERT 
    TO authenticated 
    WITH CHECK (true);
    
    RAISE NOTICE 'Created insert policy for blood_banks';
END $$;

-- Create update policy
DO $$
BEGIN
    CREATE POLICY "Users can update their own blood banks" 
    ON public.blood_banks 
    FOR UPDATE 
    TO authenticated 
    USING (user_id = auth.uid());
    
    RAISE NOTICE 'Created update policy for blood_banks';
END $$;

-- Create delete policy
DO $$
BEGIN
    CREATE POLICY "Users can delete their own blood banks" 
    ON public.blood_banks 
    FOR DELETE 
    TO authenticated 
    USING (user_id = auth.uid());
    
    RAISE NOTICE 'Created delete policy for blood_banks';
END $$;

-- Ensure blood_inventory table has units_available instead of quantity
DO $$
DECLARE
    column_exists BOOLEAN;
BEGIN
    -- Check if 'units_available' column exists
    SELECT EXISTS (
        SELECT 1
        FROM information_schema.columns
        WHERE table_schema = 'public'
        AND table_name = 'blood_inventory'
        AND column_name = 'units_available'
    ) INTO column_exists;
    
    IF NOT column_exists THEN
        -- Check if 'quantity' column exists (to rename it)
        SELECT EXISTS (
            SELECT 1
            FROM information_schema.columns
            WHERE table_schema = 'public'
            AND table_name = 'blood_inventory'
            AND column_name = 'quantity'
        ) INTO column_exists;
        
        IF column_exists THEN
            -- Rename quantity to units_available
            ALTER TABLE public.blood_inventory RENAME COLUMN quantity TO units_available;
            RAISE NOTICE 'Renamed quantity column to units_available in blood_inventory table';
        ELSE
            -- Add units_available column if neither exists
            ALTER TABLE public.blood_inventory ADD COLUMN units_available INTEGER NOT NULL DEFAULT 0;
            RAISE NOTICE 'Added units_available column to blood_inventory table';
        END IF;
    END IF;
END $$;

-- Also fix blood_inventory RLS policies
ALTER TABLE public.blood_inventory DISABLE ROW LEVEL SECURITY;

-- Reset policies
DO $$
BEGIN
    DROP POLICY IF EXISTS "Anyone can view blood inventory" ON public.blood_inventory;
    DROP POLICY IF EXISTS "Users can manage their blood bank inventory" ON public.blood_inventory;
    
    RAISE NOTICE 'Dropped existing policies on blood_inventory table';
END $$;

-- Re-enable RLS
ALTER TABLE public.blood_inventory ENABLE ROW LEVEL SECURITY;

-- Create view policy
DO $$
BEGIN
    CREATE POLICY "Anyone can view blood inventory" 
    ON public.blood_inventory 
    FOR SELECT 
    TO authenticated 
    USING (true);
    
    RAISE NOTICE 'Created view policy for blood_inventory';
END $$;

-- Create insert/update/delete policy
DO $$
BEGIN
    CREATE POLICY "Blood bank owners can manage inventory" 
    ON public.blood_inventory 
    FOR ALL 
    TO authenticated 
    USING (
        blood_bank_id IN (
            SELECT id FROM public.blood_banks 
            WHERE user_id = auth.uid()
        )
    )
    WITH CHECK (
        blood_bank_id IN (
            SELECT id FROM public.blood_banks 
            WHERE user_id = auth.uid()
        )
    );
    
    RAISE NOTICE 'Created management policy for blood_inventory';
END $$; 