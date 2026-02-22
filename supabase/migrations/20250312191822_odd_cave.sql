/*
  # Add Donor Management Features

  1. Updates to existing tables
    - Add location fields to donors table
    - Add contact request tracking
    - Add notification preferences

  2. New Tables
    - contact_requests
    - notification_preferences
    - donor_responses

  3. Security
    - Update RLS policies
    - Add new policies for new tables
*/

-- Add location fields to donors table
ALTER TABLE donors
ADD COLUMN IF NOT EXISTS latitude numeric,
ADD COLUMN IF NOT EXISTS longitude numeric,
ADD COLUMN IF NOT EXISTS response_rate numeric DEFAULT 100,
ADD COLUMN IF NOT EXISTS status text DEFAULT 'active'::text;

-- Create contact_requests table
CREATE TABLE IF NOT EXISTS contact_requests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  donor_id uuid REFERENCES donors(id) NOT NULL,
  recipient_name text NOT NULL,
  contact_number text NOT NULL,
  hospital_name text NOT NULL,
  units_required integer NOT NULL,
  urgency_level text NOT NULL DEFAULT 'normal',
  message text,
  status text DEFAULT 'pending',
  created_at timestamptz DEFAULT now(),
  updated_at timestamptz DEFAULT now()
);

-- Create notification_preferences table
CREATE TABLE IF NOT EXISTS notification_preferences (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid REFERENCES auth.users NOT NULL,
  sms_enabled boolean DEFAULT true,
  email_enabled boolean DEFAULT true,
  push_enabled boolean DEFAULT true,
  created_at timestamptz DEFAULT now(),
  updated_at timestamptz DEFAULT now(),
  CONSTRAINT unique_user_preferences UNIQUE(user_id)
);

-- Create donor_responses table
CREATE TABLE IF NOT EXISTS donor_responses (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  request_id uuid REFERENCES emergency_requests(id) NOT NULL,
  donor_id uuid REFERENCES donors(id) NOT NULL,
  response text NOT NULL,
  response_time timestamptz DEFAULT now(),
  created_at timestamptz DEFAULT now(),
  updated_at timestamptz DEFAULT now()
);

-- Enable RLS on new tables
ALTER TABLE contact_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE notification_preferences ENABLE ROW LEVEL SECURITY;
ALTER TABLE donor_responses ENABLE ROW LEVEL SECURITY;

-- Policies for contact_requests
CREATE POLICY "Users can view their own contact requests"
  ON contact_requests
  FOR SELECT
  TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM donors
      WHERE donors.id = contact_requests.donor_id
      AND donors.user_id = auth.uid()
    )
  );

CREATE POLICY "Users can create contact requests"
  ON contact_requests
  FOR INSERT
  TO authenticated
  WITH CHECK (true);

-- Policies for notification_preferences
CREATE POLICY "Users can manage their notification preferences"
  ON notification_preferences
  FOR ALL
  TO authenticated
  USING (auth.uid() = user_id)
  WITH CHECK (auth.uid() = user_id);

-- Policies for donor_responses
CREATE POLICY "Donors can manage their responses"
  ON donor_responses
  FOR ALL
  TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM donors
      WHERE donors.id = donor_responses.donor_id
      AND donors.user_id = auth.uid()
    )
  )
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM donors
      WHERE donors.id = donor_responses.donor_id
      AND donors.user_id = auth.uid()
    )
  );

-- Add triggers for updated_at
CREATE TRIGGER update_contact_requests_updated_at
  BEFORE UPDATE ON contact_requests
  FOR EACH ROW
  EXECUTE FUNCTION update_updated_at_column();

CREATE TRIGGER update_notification_preferences_updated_at
  BEFORE UPDATE ON notification_preferences
  FOR EACH ROW
  EXECUTE FUNCTION update_updated_at_column();

CREATE TRIGGER update_donor_responses_updated_at
  BEFORE UPDATE ON donor_responses
  FOR EACH ROW
  EXECUTE FUNCTION update_updated_at_column();

-- Add indexes for performance
CREATE INDEX IF NOT EXISTS idx_donors_location ON donors (latitude, longitude);
CREATE INDEX IF NOT EXISTS idx_donors_blood_type ON donors (blood_type);
CREATE INDEX IF NOT EXISTS idx_donors_status ON donors (status);
CREATE INDEX IF NOT EXISTS idx_donors_last_donation ON donors (last_donation_date);
CREATE INDEX IF NOT EXISTS idx_emergency_requests_blood_type ON emergency_requests (blood_type);
CREATE INDEX IF NOT EXISTS idx_emergency_requests_status ON emergency_requests (status);