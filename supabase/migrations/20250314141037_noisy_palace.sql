/*
  # Add Blood Bank Management System

  1. New Tables
    - `blood_banks`
      - Store blood bank facility information
      - Track registration and contact details
    - `blood_inventory`
      - Track blood units available for each blood type
      - Store last update timestamp
    
  2. Security
    - Enable RLS
    - Add policies for blood bank access
*/

-- Create blood_banks table
CREATE TABLE IF NOT EXISTS blood_banks (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid REFERENCES auth.users NOT NULL,
  name text NOT NULL,
  address text NOT NULL,
  contact_number text NOT NULL,
  email text UNIQUE NOT NULL,
  license_number text,
  is_verified boolean DEFAULT false,
  status text DEFAULT 'active',
  created_at timestamptz DEFAULT now(),
  updated_at timestamptz DEFAULT now(),
  CONSTRAINT unique_blood_bank_user UNIQUE(user_id)
);

-- Create blood_inventory table
CREATE TABLE IF NOT EXISTS blood_inventory (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  blood_bank_id uuid REFERENCES blood_banks(id) NOT NULL,
  blood_type text NOT NULL,
  units_available integer NOT NULL DEFAULT 0,
  last_updated timestamptz DEFAULT now(),
  created_at timestamptz DEFAULT now(),
  updated_at timestamptz DEFAULT now(),
  CONSTRAINT unique_blood_bank_type UNIQUE(blood_bank_id, blood_type)
);

-- Enable RLS
ALTER TABLE blood_banks ENABLE ROW LEVEL SECURITY;
ALTER TABLE blood_inventory ENABLE ROW LEVEL SECURITY;

-- Policies for blood_banks
CREATE POLICY "Blood banks can manage their own profile"
  ON blood_banks
  FOR ALL
  TO authenticated
  USING (auth.uid() = user_id)
  WITH CHECK (auth.uid() = user_id);

CREATE POLICY "Anyone can view blood bank profiles"
  ON blood_banks
  FOR SELECT
  TO authenticated
  USING (true);

-- Policies for blood_inventory
CREATE POLICY "Blood banks can manage their own inventory"
  ON blood_inventory
  FOR ALL
  TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM blood_banks
      WHERE blood_banks.id = blood_inventory.blood_bank_id
      AND blood_banks.user_id = auth.uid()
    )
  )
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM blood_banks
      WHERE blood_banks.id = blood_inventory.blood_bank_id
      AND blood_banks.user_id = auth.uid()
    )
  );

CREATE POLICY "Anyone can view blood inventory"
  ON blood_inventory
  FOR SELECT
  TO authenticated
  USING (true);

-- Add triggers for updated_at
CREATE TRIGGER update_blood_banks_updated_at
  BEFORE UPDATE ON blood_banks
  FOR EACH ROW
  EXECUTE FUNCTION update_updated_at_column();

CREATE TRIGGER update_blood_inventory_updated_at
  BEFORE UPDATE ON blood_inventory
  FOR EACH ROW
  EXECUTE FUNCTION update_updated_at_column();

-- Add indexes
CREATE INDEX IF NOT EXISTS idx_blood_banks_status ON blood_banks(status);
CREATE INDEX IF NOT EXISTS idx_blood_inventory_type ON blood_inventory(blood_type);
CREATE INDEX IF NOT EXISTS idx_blood_inventory_bank ON blood_inventory(blood_bank_id);