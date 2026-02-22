-- Fix storage buckets for document uploads

-- First, check if the 'documents' bucket exists and create it if not
DO $$
DECLARE
  bucket_exists BOOLEAN;
BEGIN
  -- Check if bucket exists
  SELECT EXISTS (
    SELECT 1
    FROM storage.buckets
    WHERE name = 'documents'
  ) INTO bucket_exists;

  -- Create the bucket if it doesn't exist
  IF NOT bucket_exists THEN
    INSERT INTO storage.buckets (id, name, public)
    VALUES ('documents', 'documents', FALSE);
    RAISE NOTICE 'Created documents bucket';
  END IF;
END $$;

-- Next, check if the 'blood-bank-documents' bucket exists and create it if not
DO $$
DECLARE
  bucket_exists BOOLEAN;
BEGIN
  -- Check if bucket exists
  SELECT EXISTS (
    SELECT 1
    FROM storage.buckets
    WHERE name = 'blood-bank-documents'
  ) INTO bucket_exists;

  -- Create the bucket if it doesn't exist
  IF NOT bucket_exists THEN
    INSERT INTO storage.buckets (id, name, public)
    VALUES ('blood-bank-documents', 'blood-bank-documents', FALSE);
    RAISE NOTICE 'Created blood-bank-documents bucket';
  END IF;
END $$;

-- Set up storage policies for documents bucket
DO $$
BEGIN
  -- Remove existing policies to avoid conflicts
  BEGIN
    DROP POLICY IF EXISTS "Allow authenticated document uploads" ON storage.objects;
  EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'Error dropping policy: %', SQLERRM;
  END;

  -- Create upload policy for documents bucket
  CREATE POLICY "Allow authenticated document uploads"
    ON storage.objects FOR INSERT
    TO authenticated
    WITH CHECK (bucket_id = 'documents');

  -- Remove existing policies to avoid conflicts
  BEGIN
    DROP POLICY IF EXISTS "Allow individual access to documents" ON storage.objects;
  EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'Error dropping policy: %', SQLERRM;
  END;

  -- Create access policy for documents bucket
  CREATE POLICY "Allow individual access to documents"
    ON storage.objects FOR SELECT
    TO authenticated
    USING (bucket_id = 'documents');
    
  RAISE NOTICE 'Documents bucket policies configured';
END $$;

-- Set up storage policies for blood-bank-documents bucket
DO $$
BEGIN
  -- Remove existing policies to avoid conflicts
  BEGIN
    DROP POLICY IF EXISTS "Allow authenticated blood bank document uploads" ON storage.objects;
  EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'Error dropping policy: %', SQLERRM;
  END;

  -- Create upload policy for blood-bank-documents bucket
  CREATE POLICY "Allow authenticated blood bank document uploads"
    ON storage.objects FOR INSERT
    TO authenticated
    WITH CHECK (bucket_id = 'blood-bank-documents');

  -- Remove existing policies to avoid conflicts
  BEGIN
    DROP POLICY IF EXISTS "Allow individual access to blood bank documents" ON storage.objects;
  EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'Error dropping policy: %', SQLERRM;
  END;

  -- Create access policy for blood-bank-documents bucket
  CREATE POLICY "Allow individual access to blood bank documents"
    ON storage.objects FOR SELECT
    TO authenticated
    USING (bucket_id = 'blood-bank-documents');
    
  RAISE NOTICE 'Blood bank documents bucket policies configured';
END $$;

-- Add delete policies for both buckets
DO $$
BEGIN
  -- Remove existing policies to avoid conflicts
  BEGIN
    DROP POLICY IF EXISTS "Allow authenticated to delete documents" ON storage.objects;
  EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'Error dropping policy: %', SQLERRM;
  END;

  -- Create delete policy for documents bucket
  CREATE POLICY "Allow authenticated to delete documents"
    ON storage.objects FOR DELETE
    TO authenticated
    USING (bucket_id IN ('documents', 'blood-bank-documents'));
    
  RAISE NOTICE 'Document deletion policies configured';
END $$;

-- Storage buckets and policies have been configured successfully. 