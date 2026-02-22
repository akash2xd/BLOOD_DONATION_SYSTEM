/*
  # Create Donor Management System Tables

  1. New Tables
    - `donors`
      - `id` (uuid, primary key)
      - `user_id` (uuid, references auth.users)
      - `first_name` (text)
      - `last_name` (text)
      - `date_of_birth` (date)
      - `blood_type` (text)
      - `gender` (text)
      - `phone` (text)
      - `address` (text)
      - `medical_conditions` (text[])
      - `last_donation_date` (timestamptz)
      - `is_available` (boolean)
      - `created_at` (timestamptz)
      - `updated_at` (timestamptz)

    - `emergency_requests`
      - `id` (uuid, primary key)
      - `patient_name` (text)
      - `blood_type` (text)
      - `units_required` (integer)
      - `hospital_name` (text)
      - `hospital_address` (text)
      - `contact_person` (text)
      - `contact_number` (text)
      - `notes` (text)
      - `status` (text)
      - `urgency_level` (text)
      - `created_at` (timestamptz)
      - `updated_at` (timestamptz)

    - `request_notifications`
      - `id` (uuid, primary key)
      - `request_id` (uuid, references emergency_requests)
      - `donor_id` (uuid, references donors)
      - `status` (text)
      - `created_at` (timestamptz)
      - `updated_at` (timestamptz)

  2. Security
    - Enable RLS on all tables
    - Add policies for authenticated users
*/

-- Create donors table
CREATE TABLE IF NOT EXISTS donors (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid REFERENCES auth.users NOT NULL,
  first_name text NOT NULL,
  last_name text NOT NULL,
  date_of_birth date NOT NULL,
  blood_type text NOT NULL,
  gender text NOT NULL,
  phone text NOT NULL,
  address text NOT NULL,
  medical_conditions text[] DEFAULT '{}',
  last_donation_date timestamptz,
  is_available boolean DEFAULT true,
  created_at timestamptz DEFAULT now(),
  updated_at timestamptz DEFAULT now(),
  CONSTRAINT unique_user_id UNIQUE(user_id)
);

-- Create emergency_requests table
CREATE TABLE IF NOT EXISTS emergency_requests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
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
  created_at timestamptz DEFAULT now(),
  updated_at timestamptz DEFAULT now()
);

-- Create request_notifications table
CREATE TABLE IF NOT EXISTS request_notifications (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  request_id uuid REFERENCES emergency_requests NOT NULL,
  donor_id uuid REFERENCES donors NOT NULL,
  status text NOT NULL DEFAULT 'pending',
  created_at timestamptz DEFAULT now(),
  updated_at timestamptz DEFAULT now()
);

-- Enable Row Level Security
ALTER TABLE donors ENABLE ROW LEVEL SECURITY;
ALTER TABLE emergency_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE request_notifications ENABLE ROW LEVEL SECURITY;

-- Policies for donors table
CREATE POLICY "Users can view their own donor profile"
  ON donors
  FOR SELECT
  TO authenticated
  USING (auth.uid() = user_id);

CREATE POLICY "Users can update their own donor profile"
  ON donors
  FOR UPDATE
  TO authenticated
  USING (auth.uid() = user_id);

CREATE POLICY "Users can insert their own donor profile"
  ON donors
  FOR INSERT
  TO authenticated
  WITH CHECK (auth.uid() = user_id);

-- Policies for emergency_requests table
CREATE POLICY "Anyone can create emergency requests"
  ON emergency_requests
  FOR INSERT
  TO authenticated
  WITH CHECK (true);

CREATE POLICY "Anyone can view emergency requests"
  ON emergency_requests
  FOR SELECT
  TO authenticated
  USING (true);

-- Policies for request_notifications table
CREATE POLICY "Donors can view their notifications"
  ON request_notifications
  FOR SELECT
  TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM donors
      WHERE donors.id = request_notifications.donor_id
      AND donors.user_id = auth.uid()
    )
  );

-- Create function to update updated_at timestamp
CREATE OR REPLACE FUNCTION update_updated_at_column()
RETURNS TRIGGER AS $$
BEGIN
  NEW.updated_at = now();
  RETURN NEW;
END;
$$ language 'plpgsql';

-- Create triggers for updated_at only if they don't exist
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'update_donors_updated_at') THEN
    CREATE TRIGGER update_donors_updated_at
      BEFORE UPDATE ON donors
      FOR EACH ROW
      EXECUTE FUNCTION update_updated_at_column();
  END IF;

  IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'update_emergency_requests_updated_at') THEN
    CREATE TRIGGER update_emergency_requests_updated_at
      BEFORE UPDATE ON emergency_requests
      FOR EACH ROW
      EXECUTE FUNCTION update_updated_at_column();
  END IF;

  IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'update_request_notifications_updated_at') THEN
    CREATE TRIGGER update_request_notifications_updated_at
      BEFORE UPDATE ON request_notifications
      FOR EACH ROW
      EXECUTE FUNCTION update_updated_at_column();
  END IF;
END $$;