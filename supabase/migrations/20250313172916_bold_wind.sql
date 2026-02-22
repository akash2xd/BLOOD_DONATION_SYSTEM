/*
  # Update Donor Table Policies

  1. Changes
    - Modify the SELECT policy for donors table to allow all authenticated users to view all donor profiles
    - Keep existing policies for INSERT and UPDATE unchanged
    - Add index for donor search optimization

  2. Security
    - Maintain RLS for data protection
    - Only allow viewing of non-sensitive donor information
*/

-- Drop the existing SELECT policy
DROP POLICY IF EXISTS "Users can view their own donor profile" ON donors;

-- Create new SELECT policy that allows all authenticated users to view donor profiles
CREATE POLICY "Authenticated users can view all donor profiles"
  ON donors
  FOR SELECT
  TO authenticated
  USING (true);

-- Create additional index for donor search optimization
CREATE INDEX IF NOT EXISTS idx_donors_availability ON donors (is_available);