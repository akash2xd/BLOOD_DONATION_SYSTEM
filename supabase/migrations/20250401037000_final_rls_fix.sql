-- Final approach: disable RLS temporarily to confirm bucket access

-- First ensure the bucket is public
UPDATE storage.buckets
SET public = true
WHERE name = 'blood-bank-documents';

-- Temporarily disable RLS to verify it's working
ALTER TABLE storage.objects DISABLE ROW LEVEL SECURITY;

-- Then create a fully permissive policy for the bucket
CREATE POLICY "Full access to blood-bank-documents"
ON storage.objects FOR ALL
TO anon, authenticated
USING (bucket_id = 'blood-bank-documents')
WITH CHECK (bucket_id = 'blood-bank-documents');

-- Enable RLS again with the permissive policy in place
ALTER TABLE storage.objects ENABLE ROW LEVEL SECURITY;

-- Verify we have the right policy in place
DO $$
DECLARE
  has_policy BOOLEAN;
BEGIN
  SELECT EXISTS (
    SELECT 1 FROM pg_policies 
    WHERE tablename = 'objects' 
    AND schemaname = 'storage'
    AND policyname = 'Full access to blood-bank-documents'
  ) INTO has_policy;
  
  IF has_policy THEN
    RAISE NOTICE 'Full access policy is in place';
  ELSE
    RAISE NOTICE 'Full access policy is NOT in place';
  END IF;
END $$; 