/*
  # Add Blood Donation Tracking and Certificates

  1. New Tables
    - `blood_donations`
      - Track completed donations
      - Store donation details and verification status
    - `donation_certificates`
      - Store digital certificates for verified donations
    - `donor_rewards`
      - Track donor reward points and achievements

  2. Security
    - Enable RLS on all tables
    - Add policies for authenticated users
*/

-- Create blood_donations table
CREATE TABLE IF NOT EXISTS blood_donations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  donor_id uuid REFERENCES donors(id) NOT NULL,
  request_id uuid REFERENCES emergency_requests(id) NOT NULL,
  units_donated integer NOT NULL,
  donation_date timestamptz NOT NULL,
  recipient_confirmed boolean DEFAULT false,
  donor_confirmed boolean DEFAULT false,
  verification_status text DEFAULT 'pending',
  hospital_name text NOT NULL,
  hospital_address text NOT NULL,
  notes text,
  created_at timestamptz DEFAULT now(),
  updated_at timestamptz DEFAULT now()
);

-- Create donation_certificates table
CREATE TABLE IF NOT EXISTS donation_certificates (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  donation_id uuid REFERENCES blood_donations(id) NOT NULL,
  certificate_number text UNIQUE NOT NULL,
  issued_date timestamptz DEFAULT now(),
  certificate_url text NOT NULL,
  created_at timestamptz DEFAULT now(),
  updated_at timestamptz DEFAULT now()
);

-- Create donor_rewards table
CREATE TABLE IF NOT EXISTS donor_rewards (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  donor_id uuid REFERENCES donors(id) NOT NULL,
  points integer DEFAULT 0,
  lifetime_donations integer DEFAULT 0,
  current_tier text DEFAULT 'bronze',
  achievements jsonb DEFAULT '[]',
  created_at timestamptz DEFAULT now(),
  updated_at timestamptz DEFAULT now(),
  CONSTRAINT unique_donor_rewards UNIQUE(donor_id)
);

-- Enable RLS
ALTER TABLE blood_donations ENABLE ROW LEVEL SECURITY;
ALTER TABLE donation_certificates ENABLE ROW LEVEL SECURITY;
ALTER TABLE donor_rewards ENABLE ROW LEVEL SECURITY;

-- Policies for blood_donations
CREATE POLICY "Users can view their own donations"
  ON blood_donations
  FOR SELECT
  TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM donors
      WHERE donors.id = blood_donations.donor_id
      AND donors.user_id = auth.uid()
    )
  );

CREATE POLICY "Users can confirm their donations"
  ON blood_donations
  FOR UPDATE
  TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM donors
      WHERE donors.id = blood_donations.donor_id
      AND donors.user_id = auth.uid()
    )
  );

-- Policies for donation_certificates
CREATE POLICY "Users can view their own certificates"
  ON donation_certificates
  FOR SELECT
  TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM blood_donations
      JOIN donors ON donors.id = blood_donations.donor_id
      WHERE blood_donations.id = donation_certificates.donation_id
      AND donors.user_id = auth.uid()
    )
  );

-- Policies for donor_rewards
CREATE POLICY "Users can view their own rewards"
  ON donor_rewards
  FOR SELECT
  TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM donors
      WHERE donors.id = donor_rewards.donor_id
      AND donors.user_id = auth.uid()
    )
  );

-- Add triggers for updated_at
CREATE TRIGGER update_blood_donations_updated_at
  BEFORE UPDATE ON blood_donations
  FOR EACH ROW
  EXECUTE FUNCTION update_updated_at_column();

CREATE TRIGGER update_donation_certificates_updated_at
  BEFORE UPDATE ON donation_certificates
  FOR EACH ROW
  EXECUTE FUNCTION update_updated_at_column();

CREATE TRIGGER update_donor_rewards_updated_at
  BEFORE UPDATE ON donor_rewards
  FOR EACH ROW
  EXECUTE FUNCTION update_updated_at_column();

-- Add indexes
CREATE INDEX IF NOT EXISTS idx_blood_donations_donor ON blood_donations (donor_id);
CREATE INDEX IF NOT EXISTS idx_blood_donations_request ON blood_donations (request_id);
CREATE INDEX IF NOT EXISTS idx_donation_certificates_donation ON donation_certificates (donation_id);
CREATE INDEX IF NOT EXISTS idx_donor_rewards_donor ON donor_rewards (donor_id);