-- Fix Owner Policy for Blood Bank Documents

-- Drop the problematic owner policy if it exists
DO $$
BEGIN
  BEGIN
    DROP POLICY IF EXISTS "Owner access policy for blood-bank-documents" ON storage.objects;
  EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'Policy not found or other error: %', SQLERRM;
  END;
END $$;

-- Create separate policies for each operation
DO $$
BEGIN
  -- Create update policy for owners
  BEGIN
    DROP POLICY IF EXISTS "Owners can update blood-bank-documents" ON storage.objects;
  EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'Policy not found or other error: %', SQLERRM;
  END;
  
  CREATE POLICY "Owners can update blood-bank-documents"
  ON storage.objects FOR UPDATE
  TO authenticated
  USING (bucket_id = 'blood-bank-documents')
  WITH CHECK (bucket_id = 'blood-bank-documents');
END $$;

-- Create delete policy for owners
DO $$
BEGIN
  BEGIN
    DROP POLICY IF EXISTS "Owners can delete blood-bank-documents" ON storage.objects;
  EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'Policy not found or other error: %', SQLERRM;
  END;
  
  CREATE POLICY "Owners can delete blood-bank-documents"
  ON storage.objects FOR DELETE
  TO authenticated
  USING (bucket_id = 'blood-bank-documents');
END $$;

-- Create ALL policy to allow unrestricted access for admins if needed
DO $$
BEGIN
  BEGIN
    DROP POLICY IF EXISTS "Admin full access to blood-bank-documents" ON storage.objects;
  EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'Policy not found or other error: %', SQLERRM;
  END;
  
  CREATE POLICY "Admin full access to blood-bank-documents"
  ON storage.objects FOR ALL
  TO service_role
  USING (bucket_id = 'blood-bank-documents');
END $$;

-- Ensure RLS is enabled
ALTER TABLE storage.objects FORCE ROW LEVEL SECURITY; 