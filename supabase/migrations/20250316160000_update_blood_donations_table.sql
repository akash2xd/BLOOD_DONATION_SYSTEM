-- Add missing columns to blood_donations table
ALTER TABLE blood_donations
ADD COLUMN IF NOT EXISTS blood_type TEXT NOT NULL,
ADD COLUMN IF NOT EXISTS verification_status TEXT NOT NULL DEFAULT 'pending',
ADD COLUMN IF NOT EXISTS donor_confirmed BOOLEAN NOT NULL DEFAULT false,
ADD COLUMN IF NOT EXISTS recipient_confirmed BOOLEAN NOT NULL DEFAULT false,
ADD COLUMN IF NOT EXISTS points_earned INTEGER NOT NULL DEFAULT 100;

-- Make hospital_address nullable
ALTER TABLE blood_donations
ALTER COLUMN hospital_address DROP NOT NULL;

-- Add check constraint for blood type
ALTER TABLE blood_donations
ADD CONSTRAINT blood_donations_blood_type_check
CHECK (blood_type IN ('A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-'));

-- Add check constraint for verification status
ALTER TABLE blood_donations
ADD CONSTRAINT blood_donations_verification_status_check
CHECK (verification_status IN ('pending', 'verified', 'rejected'));

-- Create index for better query performance
CREATE INDEX IF NOT EXISTS idx_blood_donations_donor_id ON blood_donations(donor_id);
CREATE INDEX IF NOT EXISTS idx_blood_donations_donation_date ON blood_donations(donation_date DESC);

-- Update existing rows to have default values
UPDATE blood_donations
SET 
  blood_type = (
    SELECT blood_type 
    FROM donors 
    WHERE donors.id = blood_donations.donor_id
  )
WHERE blood_type IS NULL;

-- Enable RLS for blood_donations if not already enabled
ALTER TABLE blood_donations ENABLE ROW LEVEL SECURITY;

-- Drop existing policies if any
DROP POLICY IF EXISTS "Users can view their own donations" ON blood_donations;
DROP POLICY IF EXISTS "Users can insert donations" ON blood_donations;
DROP POLICY IF EXISTS "Emergency request owners can view donations" ON blood_donations;

-- Add policies for blood_donations
CREATE POLICY "Users can view their own donations"
  ON blood_donations
  FOR SELECT
  TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM donors
      WHERE donors.id = blood_donations.donor_id
      AND donors.user_id = auth.uid()
    ) OR
    EXISTS (
      SELECT 1 FROM emergency_requests
      WHERE emergency_requests.id = blood_donations.request_id
      AND emergency_requests.user_id = auth.uid()
    )
  );

CREATE POLICY "Users can insert donations"
  ON blood_donations
  FOR INSERT
  TO authenticated
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM emergency_requests
      WHERE emergency_requests.id = blood_donations.request_id
      AND emergency_requests.user_id = auth.uid()
    )
  );

-- Grant necessary permissions
GRANT ALL ON TABLE blood_donations TO authenticated; 