-- Check the status of the blood-bank-documents bucket

-- Verify bucket exists and is public
DO $$
DECLARE
  bucket_exists BOOLEAN;
  is_public BOOLEAN;
BEGIN
  -- Check if the bucket exists
  SELECT EXISTS (
    SELECT 1
    FROM storage.buckets
    WHERE name = 'blood-bank-documents'
  ) INTO bucket_exists;
  
  IF bucket_exists THEN
    -- Check if the bucket is public
    SELECT public
    FROM storage.buckets
    WHERE name = 'blood-bank-documents'
    INTO is_public;
    
    RAISE NOTICE 'blood-bank-documents bucket exists, public: %', is_public;
  ELSE
    RAISE NOTICE 'blood-bank-documents bucket does not exist';
  END IF;
END $$;

-- List policies for the bucket
DO $$
DECLARE
  policy_name TEXT;
  policy_operation TEXT;
BEGIN
  RAISE NOTICE 'Existing policies for storage.objects:';
  
  FOR policy_name, policy_operation IN
    SELECT p.policyname, p.cmd
    FROM pg_policies p
    WHERE p.schemaname = 'storage' AND p.tablename = 'objects'
  LOOP
    RAISE NOTICE 'Policy: %, Operation: %', policy_name, policy_operation;
  END LOOP;
END $$; 