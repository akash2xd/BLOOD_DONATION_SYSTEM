-- Fix for the row-level security policy violation in emergency_requests table
-- This script adds a permissive policy to allow authenticated users to insert rows

-- First, check the existing policies on the emergency_requests table
DO $$
DECLARE
  policy_exists BOOLEAN;
BEGIN
  SELECT EXISTS (
    SELECT FROM pg_policies 
    WHERE schemaname = 'public' AND tablename = 'emergency_requests'
  ) INTO policy_exists;
  
  IF policy_exists THEN
    RAISE NOTICE 'Existing policies found on emergency_requests table';
  ELSE
    RAISE NOTICE 'No policies found on emergency_requests table';
  END IF;
END $$;

-- Create a permissive RLS policy for INSERT operations
CREATE POLICY emergency_requests_insert_policy 
ON public.emergency_requests
FOR INSERT 
TO authenticated
WITH CHECK (true);

-- Create a permissive RLS policy for SELECT operations
CREATE POLICY emergency_requests_select_policy 
ON public.emergency_requests
FOR SELECT
TO authenticated
USING (true);

-- Update policy for DELETE if needed
CREATE POLICY emergency_requests_delete_policy
ON public.emergency_requests
FOR DELETE
TO authenticated
USING (auth.uid() = requester_id);

-- Create a permissive RLS policy for UPDATE operations
CREATE POLICY emergency_requests_update_policy
ON public.emergency_requests
FOR UPDATE
TO authenticated
USING (auth.uid() = requester_id)
WITH CHECK (auth.uid() = requester_id);

-- Enable RLS on the table if not already enabled
ALTER TABLE public.emergency_requests ENABLE ROW LEVEL SECURITY;

-- Verify the policies
DO $$
BEGIN
  RAISE NOTICE 'Row-level security policies for emergency_requests table have been updated.';
  RAISE NOTICE 'Users can now insert new emergency requests.';
END $$; 