-- First, drop all existing policies
DROP POLICY IF EXISTS "Donors can manage their responses" ON donor_responses;
DROP POLICY IF EXISTS "Anyone can insert donor responses" ON donor_responses;
DROP POLICY IF EXISTS "Users can view their own donor responses" ON donor_responses;
DROP POLICY IF EXISTS "Users can update their own donor responses" ON donor_responses;
DROP POLICY IF EXISTS "Users can delete their own donor responses" ON donor_responses;

-- Create a simple, permissive policy first to test
CREATE POLICY "Enable all access for authenticated users"
  ON donor_responses
  FOR ALL
  TO authenticated
  USING (true)
  WITH CHECK (true);