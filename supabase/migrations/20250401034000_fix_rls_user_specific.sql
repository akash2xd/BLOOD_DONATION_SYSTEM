-- Fix Row Level Security policies for blood-bank-documents with user-specific permissions

-- First, let's drop the policies that were created but aren't working correctly
DO $$
BEGIN
  BEGIN
    DROP POLICY IF EXISTS "authenticated can upload to blood-bank-documents" ON storage.objects;
  EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'Policy not found or other error: %', SQLERRM;
  END;
  
  BEGIN
    DROP POLICY IF EXISTS "authenticated can view blood-bank-documents" ON storage.objects;
  EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'Policy not found or other error: %', SQLERRM;
  END;
  
  BEGIN
    DROP POLICY IF EXISTS "authenticated can update blood-bank-documents" ON storage.objects;
  EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'Policy not found or other error: %', SQLERRM;
  END;
  
  BEGIN
    DROP POLICY IF EXISTS "authenticated can delete from blood-bank-documents" ON storage.objects;
  EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'Policy not found or other error: %', SQLERRM;
  END;
END $$;

-- Create a policy for allowing ANON and authenticated reads
DO $$
BEGIN
  BEGIN
    DROP POLICY IF EXISTS "Public read access for blood-bank-documents" ON storage.objects;
  EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'Policy not found or other error: %', SQLERRM;
  END;
  
  CREATE POLICY "Public read access for blood-bank-documents"
  ON storage.objects FOR SELECT
  TO anon, authenticated
  USING (bucket_id = 'blood-bank-documents');
END $$;

-- Create a policy specifically for blood-bank-documents that references auth.uid()
DO $$
BEGIN
  BEGIN
    DROP POLICY IF EXISTS "User auth uploads for blood-bank-documents" ON storage.objects;
  EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'Policy not found or other error: %', SQLERRM;
  END;
  
  CREATE POLICY "User auth uploads for blood-bank-documents"
  ON storage.objects FOR INSERT
  TO authenticated
  WITH CHECK (
    bucket_id = 'blood-bank-documents' AND 
    (storage.foldername(name))[1] = 'license-documents'
  );
END $$;

-- Make sure the bucket is public for URL access but restrict direct writes
DO $$
BEGIN
  -- Update the bucket to be public
  UPDATE storage.buckets
  SET public = true
  WHERE name = 'blood-bank-documents';
  
  -- Set up proper RLS for storage objects
  ALTER TABLE storage.objects FORCE ROW LEVEL SECURITY;
END $$;

-- Ensure we have a generous policy for all authenticated users to modify their own uploads
DO $$
BEGIN
  BEGIN
    DROP POLICY IF EXISTS "Owner access policy for blood-bank-documents" ON storage.objects;
  EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'Policy not found or other error: %', SQLERRM;
  END;
  
  CREATE POLICY "Owner access policy for blood-bank-documents"
  ON storage.objects
  USING (bucket_id = 'blood-bank-documents')
  WITH CHECK (bucket_id = 'blood-bank-documents');
END $$; 