/*
  # Add Blood Bank Request System

  1. New Tables
    - `blood_bank_requests`
      - Track blood requests from users to blood banks
      - Store request details and status
      - Include geolocation data

  2. Security
    - Enable RLS
    - Add policies for user access
*/

CREATE TABLE IF NOT EXISTS blood_bank_requests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid REFERENCES auth.users NOT NULL,
  patient_name text NOT NULL,
  blood_type text NOT NULL,
  units_required integer NOT NULL,
  hospital_name text NOT NULL,
  hospital_address text NOT NULL,
  contact_person text NOT NULL,
  contact_number text NOT NULL,
  notes text,
  status text NOT NULL DEFAULT 'pending',
  urgency_level text NOT NULL DEFAULT 'normal',
  latitude numeric,
  longitude numeric,
  created_at timestamptz DEFAULT now(),
  updated_at timestamptz DEFAULT now()
);

-- Enable RLS
ALTER TABLE blood_bank_requests ENABLE ROW LEVEL SECURITY;

-- Policies for blood_bank_requests
CREATE POLICY "Users can view their own requests"
  ON blood_bank_requests
  FOR SELECT
  TO authenticated
  USING (auth.uid() = user_id);

CREATE POLICY "Users can create requests"
  ON blood_bank_requests
  FOR INSERT
  TO authenticated
  WITH CHECK (auth.uid() = user_id);

CREATE POLICY "Users can update their own requests"
  ON blood_bank_requests
  FOR UPDATE
  TO authenticated
  USING (auth.uid() = user_id);

-- Add trigger for updated_at
CREATE TRIGGER update_blood_bank_requests_updated_at
  BEFORE UPDATE ON blood_bank_requests
  FOR EACH ROW
  EXECUTE FUNCTION update_updated_at_column();

-- Add indexes
CREATE INDEX IF NOT EXISTS idx_blood_bank_requests_user ON blood_bank_requests(user_id);
CREATE INDEX IF NOT EXISTS idx_blood_bank_requests_status ON blood_bank_requests(status);
CREATE INDEX IF NOT EXISTS idx_blood_bank_requests_blood_type ON blood_bank_requests(blood_type);