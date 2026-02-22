-- Additional storage policies for document updates

-- Add update policy for both buckets
DO $$
BEGIN
  -- Remove existing policies to avoid conflicts
  BEGIN
    DROP POLICY IF EXISTS "Allow authenticated to update documents" ON storage.objects;
  EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'Error dropping policy: %', SQLERRM;
  END;

  -- Create update policy for documents bucket
  CREATE POLICY "Allow authenticated to update documents"
    ON storage.objects FOR UPDATE
    TO authenticated
    USING (bucket_id IN ('documents', 'blood-bank-documents'));
    
  RAISE NOTICE 'Document update policies configured';
END $$; 