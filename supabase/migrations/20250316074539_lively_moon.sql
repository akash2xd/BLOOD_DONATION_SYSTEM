/*
  # Add Blood Donation Camps System

  1. New Tables
    - `donation_camps`
      - Store blood donation camp information
      - Track camp details, location, organizer info
    - `camp_registrations`
      - Track participant registrations for camps
      - Store participant details and status

  2. Security
    - Enable RLS
    - Add policies for user access
    - Add validation triggers and functions
*/

-- Create donation_camps table
CREATE TABLE IF NOT EXISTS donation_camps (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organizer_id uuid REFERENCES auth.users NOT NULL,
  name text NOT NULL,
  description text,
  location text NOT NULL,
  camp_date date NOT NULL,
  start_time time NOT NULL,
  end_time time NOT NULL,
  organizer_name text NOT NULL,
  organizer_contact text NOT NULL,
  max_participants integer,
  current_participants integer DEFAULT 0,
  status text DEFAULT 'upcoming',
  created_at timestamptz DEFAULT now(),
  updated_at timestamptz DEFAULT now(),
  CONSTRAINT valid_camp_date CHECK (camp_date >= CURRENT_DATE),
  CONSTRAINT valid_time CHECK (start_time < end_time)
);

-- Create camp_registrations table
CREATE TABLE IF NOT EXISTS camp_registrations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  camp_id uuid REFERENCES donation_camps(id) NOT NULL,
  user_id uuid REFERENCES auth.users NOT NULL,
  full_name text NOT NULL,
  date_of_birth date NOT NULL,
  blood_type text NOT NULL,
  contact_number text NOT NULL,
  last_donation_date date,
  medical_conditions text[],
  status text DEFAULT 'pending',
  created_at timestamptz DEFAULT now(),
  updated_at timestamptz DEFAULT now(),
  CONSTRAINT valid_age CHECK (
    date_of_birth <= CURRENT_DATE - INTERVAL '18 years'
  ),
  CONSTRAINT valid_last_donation CHECK (
    last_donation_date IS NULL OR 
    last_donation_date <= CURRENT_DATE - INTERVAL '90 days'
  ),
  CONSTRAINT unique_camp_registration UNIQUE(camp_id, user_id)
);

-- Enable RLS
ALTER TABLE donation_camps ENABLE ROW LEVEL SECURITY;
ALTER TABLE camp_registrations ENABLE ROW LEVEL SECURITY;

-- Drop existing policies if they exist
DO $$ 
BEGIN
  DROP POLICY IF EXISTS "Anyone can view donation camps" ON donation_camps;
  DROP POLICY IF EXISTS "Users can create donation camps" ON donation_camps;
  DROP POLICY IF EXISTS "Organizers can update their camps" ON donation_camps;
  DROP POLICY IF EXISTS "Users can view their own registrations" ON camp_registrations;
  DROP POLICY IF EXISTS "Users can register for camps" ON camp_registrations;
EXCEPTION 
  WHEN undefined_object THEN NULL;
END $$;

-- Policies for donation_camps
DO $$ 
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_policies 
    WHERE tablename = 'donation_camps' AND policyname = 'Anyone can view donation camps'
  ) THEN
    CREATE POLICY "Anyone can view donation camps"
      ON donation_camps
      FOR SELECT
      TO authenticated
      USING (true);
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_policies 
    WHERE tablename = 'donation_camps' AND policyname = 'Users can create donation camps'
  ) THEN
    CREATE POLICY "Users can create donation camps"
      ON donation_camps
      FOR INSERT
      TO authenticated
      WITH CHECK (auth.uid() = organizer_id);
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_policies 
    WHERE tablename = 'donation_camps' AND policyname = 'Organizers can update their camps'
  ) THEN
    CREATE POLICY "Organizers can update their camps"
      ON donation_camps
      FOR UPDATE
      TO authenticated
      USING (auth.uid() = organizer_id);
  END IF;
END $$;

-- Policies for camp_registrations
DO $$ 
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_policies 
    WHERE tablename = 'camp_registrations' AND policyname = 'Users can view their own registrations'
  ) THEN
    CREATE POLICY "Users can view their own registrations"
      ON camp_registrations
      FOR SELECT
      TO authenticated
      USING (auth.uid() = user_id);
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_policies 
    WHERE tablename = 'camp_registrations' AND policyname = 'Users can register for camps'
  ) THEN
    CREATE POLICY "Users can register for camps"
      ON camp_registrations
      FOR INSERT
      TO authenticated
      WITH CHECK (auth.uid() = user_id);
  END IF;
END $$;

-- Create function to update camp participants count with validation
CREATE OR REPLACE FUNCTION update_camp_participants()
RETURNS TRIGGER AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    -- Check if camp has reached maximum participants
    IF EXISTS (
      SELECT 1 FROM donation_camps
      WHERE id = NEW.camp_id
      AND max_participants IS NOT NULL
      AND current_participants >= max_participants
    ) THEN
      RAISE EXCEPTION 'Camp has reached maximum participants';
    END IF;
    
    UPDATE donation_camps
    SET current_participants = current_participants + 1
    WHERE id = NEW.camp_id;
  ELSIF TG_OP = 'DELETE' THEN
    UPDATE donation_camps
    SET current_participants = current_participants - 1
    WHERE id = OLD.camp_id;
  END IF;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- Create trigger for participants count
DROP TRIGGER IF EXISTS update_camp_participants_count ON camp_registrations;
CREATE TRIGGER update_camp_participants_count
  AFTER INSERT OR DELETE ON camp_registrations
  FOR EACH ROW
  EXECUTE FUNCTION update_camp_participants();

-- Add triggers for updated_at
DROP TRIGGER IF EXISTS update_donation_camps_updated_at ON donation_camps;
CREATE TRIGGER update_donation_camps_updated_at
  BEFORE UPDATE ON donation_camps
  FOR EACH ROW
  EXECUTE FUNCTION update_updated_at_column();

DROP TRIGGER IF EXISTS update_camp_registrations_updated_at ON camp_registrations;
CREATE TRIGGER update_camp_registrations_updated_at
  BEFORE UPDATE ON camp_registrations
  FOR EACH ROW
  EXECUTE FUNCTION update_updated_at_column();

-- Add indexes
CREATE INDEX IF NOT EXISTS idx_donation_camps_date ON donation_camps(camp_date);
CREATE INDEX IF NOT EXISTS idx_donation_camps_status ON donation_camps(status);
CREATE INDEX IF NOT EXISTS idx_camp_registrations_camp ON camp_registrations(camp_id);
CREATE INDEX IF NOT EXISTS idx_camp_registrations_user ON camp_registrations(user_id);