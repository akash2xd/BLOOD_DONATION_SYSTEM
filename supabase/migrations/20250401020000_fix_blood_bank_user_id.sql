-- Fix for blood_banks table and related functions

-- Add user_id column if it doesn't exist
DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 
        FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'blood_banks' 
        AND column_name = 'user_id'
    ) THEN
        ALTER TABLE public.blood_banks ADD COLUMN user_id UUID REFERENCES auth.users(id);
        RAISE NOTICE 'Added user_id column to blood_banks table';
    END IF;
END $$;

-- Recreate the function to handle the user_id column correctly
CREATE OR REPLACE FUNCTION get_blood_banks_needing_verification()
RETURNS TABLE (
    blood_bank_id UUID,
    user_id UUID,
    name TEXT,
    license_number TEXT,
    license_document_url TEXT,
    created_at TIMESTAMPTZ
)
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
    has_user_id BOOLEAN;
    query_text TEXT;
BEGIN
    -- Check if user_id column exists
    SELECT EXISTS (
        SELECT 1 
        FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'blood_banks' 
        AND column_name = 'user_id'
    ) INTO has_user_id;
    
    -- Build query based on column existence
    IF has_user_id THEN
        query_text := '
            SELECT 
                id as blood_bank_id,
                user_id,
                name,
                license_number,
                license_document_url,
                created_at
            FROM 
                blood_banks
            WHERE 
                license_document_url IS NOT NULL
                AND is_license_verified = false
            ORDER BY 
                created_at DESC';
    ELSE
        query_text := '
            SELECT 
                id as blood_bank_id,
                NULL::uuid as user_id,
                name,
                license_number,
                license_document_url,
                created_at
            FROM 
                blood_banks
            WHERE 
                license_document_url IS NOT NULL
                AND is_license_verified = false
            ORDER BY 
                created_at DESC';
    END IF;
    
    -- Execute the dynamic query
    RETURN QUERY EXECUTE query_text;
END;
$$;

-- Grant execute permission to authenticated users
GRANT EXECUTE ON FUNCTION get_blood_banks_needing_verification() TO authenticated;

-- Create a blood bank management policy if user_id exists
DO $$
BEGIN
    IF EXISTS (
        SELECT 1 
        FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'blood_banks' 
        AND column_name = 'user_id'
    ) THEN
        -- Drop policy if it exists
        BEGIN
            DROP POLICY IF EXISTS "Blood banks can manage their own profile" ON public.blood_banks;
        EXCEPTION WHEN OTHERS THEN
            RAISE NOTICE 'Policy does not exist: %', SQLERRM;
        END;
        
        -- Create the policy
        CREATE POLICY "Blood banks can manage their own profile"
          ON public.blood_banks
          FOR ALL
          TO authenticated
          USING (auth.uid() = user_id)
          WITH CHECK (auth.uid() = user_id);
        
        RAISE NOTICE 'Created management policy for blood banks';
    END IF;
END $$; 