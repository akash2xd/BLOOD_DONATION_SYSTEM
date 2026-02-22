-- Add blood group verification fields to donors table
ALTER TABLE public.donors
ADD COLUMN IF NOT EXISTS blood_group_document_url TEXT,
ADD COLUMN IF NOT EXISTS blood_group_document_path TEXT,
ADD COLUMN IF NOT EXISTS is_blood_group_verified BOOLEAN DEFAULT false,
ADD COLUMN IF NOT EXISTS blood_group_verified_at TIMESTAMPTZ,
ADD COLUMN IF NOT EXISTS is_blood_group_unknown BOOLEAN DEFAULT false;

-- Create a public storage bucket for blood group documents if it doesn't exist
DO $$
BEGIN
    -- We can't directly check if a bucket exists, so we'll use a try-catch block
    BEGIN
        -- Try to create the bucket with proper parameter syntax
        EXECUTE 'SELECT storage.create_bucket($1::text, $2::jsonb)'
        USING 'documents', '{"public": false, "allowed_mime_types": ["application/pdf", "image/jpeg", "image/png"], "file_size_limit": 5242880}';
    EXCEPTION WHEN OTHERS THEN
        -- If the bucket already exists, we'll get an error, which we can ignore
        RAISE NOTICE 'Bucket already exists or other error: %', SQLERRM;
    END;
END $$;

-- Create or replace policy for authenticated users to upload documents
DO $$
BEGIN
    -- Drop policy if it exists
    BEGIN
        DROP POLICY IF EXISTS "Allow authenticated uploads" ON storage.objects;
    EXCEPTION WHEN OTHERS THEN
        -- Policy doesn't exist, which is fine
        RAISE NOTICE 'Policy does not exist: %', SQLERRM;
    END;

    -- Create the policy
    CREATE POLICY "Allow authenticated uploads"
    ON storage.objects FOR INSERT
    TO authenticated
    WITH CHECK (bucket_id = 'documents');
END $$;

-- Create or replace policy for users to access their own documents
DO $$
BEGIN
    -- Drop policy if it exists
    BEGIN
        DROP POLICY IF EXISTS "Allow individual access to own documents" ON storage.objects;
    EXCEPTION WHEN OTHERS THEN
        -- Policy doesn't exist, which is fine
        RAISE NOTICE 'Policy does not exist: %', SQLERRM;
    END;

    -- Create the policy
    CREATE POLICY "Allow individual access to own documents"
    ON storage.objects FOR SELECT
    TO authenticated
    USING (bucket_id = 'documents' AND (storage.foldername(name))[1] = 'blood-group-documents');
END $$;

-- Function to get users who need blood group verification
CREATE OR REPLACE FUNCTION get_donors_needing_verification()
RETURNS TABLE (
    donor_id UUID,
    user_id UUID,
    first_name TEXT,
    last_name TEXT,
    blood_type TEXT,
    blood_group_document_url TEXT,
    created_at TIMESTAMPTZ
)
LANGUAGE SQL
SECURITY DEFINER
AS $$
    SELECT 
        id as donor_id,
        user_id,
        first_name,
        last_name,
        blood_type,
        blood_group_document_url,
        created_at
    FROM 
        donors
    WHERE 
        blood_group_document_url IS NOT NULL
        AND is_blood_group_verified = false
        AND is_blood_group_unknown = false
    ORDER BY 
        created_at DESC;
$$;

-- Grant execute permission to authenticated users
GRANT EXECUTE ON FUNCTION get_donors_needing_verification() TO authenticated; 