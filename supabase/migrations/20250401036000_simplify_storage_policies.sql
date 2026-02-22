-- Final simplified approach to storage policies

-- Make sure bucket is public (crucial for URL access)
UPDATE storage.buckets
SET public = true
WHERE name = 'blood-bank-documents';

-- Drop all previous policies for this bucket to avoid conflicts
DO $$
DECLARE
  policy_rec RECORD;
BEGIN
  FOR policy_rec IN 
    SELECT policyname
    FROM pg_policies
    WHERE schemaname = 'storage'
      AND tablename = 'objects'
      AND policyname LIKE '%blood-bank-documents%'
  LOOP
    EXECUTE format('DROP POLICY IF EXISTS %I ON storage.objects', policy_rec.policyname);
    RAISE NOTICE 'Dropped policy: %', policy_rec.policyname;
  END LOOP;
END $$;

-- Create a single policy for INSERT that doesn't restrict by auth.uid()
CREATE POLICY "Allow all authenticated users to upload to blood-bank-documents"
ON storage.objects FOR INSERT 
TO authenticated
WITH CHECK (bucket_id = 'blood-bank-documents');

-- Create a policy for SELECT that allows anyone to read
CREATE POLICY "Allow public to view blood-bank-documents"
ON storage.objects FOR SELECT
TO anon, authenticated
USING (bucket_id = 'blood-bank-documents');

-- Create a policy for UPDATE
CREATE POLICY "Allow all authenticated users to update blood-bank-documents"
ON storage.objects FOR UPDATE
TO authenticated
USING (bucket_id = 'blood-bank-documents')
WITH CHECK (bucket_id = 'blood-bank-documents');

-- Create a policy for DELETE
CREATE POLICY "Allow all authenticated users to delete from blood-bank-documents"
ON storage.objects FOR DELETE
TO authenticated
USING (bucket_id = 'blood-bank-documents');

-- Make the bucket's owner public (since that's how we're accessing it)
DO $$
BEGIN
  UPDATE storage.buckets
  SET owner = 'authenticated'
  WHERE name = 'blood-bank-documents';
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'Cannot update owner: %', SQLERRM;
END $$; 