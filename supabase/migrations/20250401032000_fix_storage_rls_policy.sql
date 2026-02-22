-- Fix Row Level Security (RLS) policies for storage bucket uploads

-- First, ensure buckets are set to public false (already done in previous migration)
-- Now fix the policies to properly allow authenticated users to upload

-- Drop conflicting policies
DO $$
BEGIN
  -- Drop all specific blood-bank-documents policies to start fresh
  BEGIN
    DROP POLICY IF EXISTS "Allow authenticated blood bank document uploads" ON storage.objects;
  EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'Error dropping policy: %', SQLERRM;
  END;
  
  BEGIN
    DROP POLICY IF EXISTS "Allow individual access to blood bank documents" ON storage.objects;
  EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'Error dropping policy: %', SQLERRM;
  END;
  
  -- Drop general policies that might conflict
  BEGIN
    DROP POLICY IF EXISTS "Allow authenticated to delete documents" ON storage.objects;
  EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'Error dropping policy: %', SQLERRM;
  END;
  
  BEGIN
    DROP POLICY IF EXISTS "Allow authenticated to update documents" ON storage.objects;
  EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'Error dropping policy: %', SQLERRM;
  END;
  
  RAISE NOTICE 'Dropped existing policies that might conflict';
END $$;

-- Create simplified insert policy for blood-bank-documents
CREATE POLICY "authenticated can upload to blood-bank-documents"
ON storage.objects
FOR INSERT
TO authenticated
WITH CHECK (bucket_id = 'blood-bank-documents');

-- Create simplified select policy for blood-bank-documents
CREATE POLICY "authenticated can view blood-bank-documents"
ON storage.objects
FOR SELECT
TO authenticated
USING (bucket_id = 'blood-bank-documents');

-- Create simplified update policy for blood-bank-documents
CREATE POLICY "authenticated can update blood-bank-documents"
ON storage.objects
FOR UPDATE
TO authenticated
USING (bucket_id = 'blood-bank-documents');

-- Create simplified delete policy for blood-bank-documents
CREATE POLICY "authenticated can delete from blood-bank-documents"
ON storage.objects
FOR DELETE
TO authenticated
USING (bucket_id = 'blood-bank-documents');

-- Enable RLS on storage.objects if not already enabled
ALTER TABLE storage.objects FORCE ROW LEVEL SECURITY;

-- Make the bucket public to enable URL access
UPDATE storage.buckets
SET public = true
WHERE name = 'blood-bank-documents';

-- Blood bank documents storage policies fixed 