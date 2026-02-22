-- Add license document verification fields to blood_banks table
ALTER TABLE public.blood_banks
ADD COLUMN IF NOT EXISTS license_document_url TEXT,
ADD COLUMN IF NOT EXISTS license_document_path TEXT,
ADD COLUMN IF NOT EXISTS is_license_verified BOOLEAN DEFAULT false,
ADD COLUMN IF NOT EXISTS license_verified_at TIMESTAMPTZ;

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
        
        -- Add constraint if it makes sense for your application
        -- This is commented out because it might fail if there are existing records
        -- ALTER TABLE public.blood_banks ADD CONSTRAINT unique_blood_bank_user UNIQUE(user_id);
    END IF;
END $$;

-- Create a public storage bucket for license documents if it doesn't exist
DO $$
BEGIN
    -- We can't directly check if a bucket exists, so we'll use a try-catch block
    BEGIN
        -- Try to create the bucket with proper parameter syntax
        EXECUTE 'SELECT storage.create_bucket($1::text, $2::jsonb)'
        USING 'blood-bank-documents', '{"public": false, "allowed_mime_types": ["application/pdf", "image/jpeg", "image/png"], "file_size_limit": 10485760}';
    EXCEPTION WHEN OTHERS THEN
        -- If the bucket already exists, we'll get an error, which we can ignore
        RAISE NOTICE 'Bucket already exists or other error: %', SQLERRM;
    END;
END $$;

-- Create or replace policy for authenticated users to upload license documents
DO $$
BEGIN
    -- Drop policy if it exists
    BEGIN
        DROP POLICY IF EXISTS "Allow authenticated license uploads" ON storage.objects;
    EXCEPTION WHEN OTHERS THEN
        -- Policy doesn't exist, which is fine
        RAISE NOTICE 'Policy does not exist: %', SQLERRM;
    END;

    -- Create the policy
    CREATE POLICY "Allow authenticated license uploads"
    ON storage.objects FOR INSERT
    TO authenticated
    WITH CHECK (bucket_id = 'blood-bank-documents');
END $$;

-- Create or replace policy for users to access their own license documents
DO $$
BEGIN
    -- Drop policy if it exists
    BEGIN
        DROP POLICY IF EXISTS "Allow individual access to license documents" ON storage.objects;
    EXCEPTION WHEN OTHERS THEN
        -- Policy doesn't exist, which is fine
        RAISE NOTICE 'Policy does not exist: %', SQLERRM;
    END;

    -- Create the policy
    CREATE POLICY "Allow individual access to license documents"
    ON storage.objects FOR SELECT
    TO authenticated
    USING (bucket_id = 'blood-bank-documents');
END $$;

-- Function to get blood banks needing license verification
-- First check if user_id column exists and use dynamic SQL to avoid errors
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