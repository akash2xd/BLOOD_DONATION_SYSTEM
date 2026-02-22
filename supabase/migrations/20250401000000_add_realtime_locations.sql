-- Add real-time location tracking for donors and blood banks

-- Enable PostGIS extension for spatial queries if not already enabled
CREATE EXTENSION IF NOT EXISTS postgis;

-- Create blood_banks table if it doesn't exist
CREATE TABLE IF NOT EXISTS blood_banks (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name TEXT NOT NULL,
  address TEXT NOT NULL,
  contact_number TEXT,
  email TEXT,
  latitude NUMERIC,
  longitude NUMERIC,
  is_verified BOOLEAN DEFAULT false,
  status TEXT DEFAULT 'active',
  created_at TIMESTAMPTZ DEFAULT now(),
  updated_at TIMESTAMPTZ DEFAULT now()
);

-- Create blood_inventory table if it doesn't exist
CREATE TABLE IF NOT EXISTS blood_inventory (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  blood_bank_id UUID REFERENCES blood_banks(id) NOT NULL,
  blood_type TEXT NOT NULL,
  units_available INTEGER NOT NULL DEFAULT 0,
  last_updated TIMESTAMPTZ DEFAULT now(),
  UNIQUE(blood_bank_id, blood_type)
);

-- Add real-time location tracking table
CREATE TABLE IF NOT EXISTS realtime_locations (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID REFERENCES auth.users NOT NULL,
  entity_type TEXT NOT NULL CHECK (entity_type IN ('donor', 'requester', 'blood_bank')),
  entity_id UUID NOT NULL,
  latitude NUMERIC NOT NULL,
  longitude NUMERIC NOT NULL,
  accuracy NUMERIC,
  last_updated TIMESTAMPTZ DEFAULT now(),
  UNIQUE(user_id, entity_type)
);

-- Add indices for faster queries
CREATE INDEX IF NOT EXISTS idx_realtime_locations_user_id ON realtime_locations(user_id);
CREATE INDEX IF NOT EXISTS idx_realtime_locations_entity ON realtime_locations(entity_type, entity_id);

-- Create spatial index if PostGIS is available
CREATE INDEX IF NOT EXISTS idx_realtime_locations_coordinates ON realtime_locations USING gist (
  ST_SetSRID(ST_MakePoint(longitude, latitude), 4326)
);

-- Make sure updated_at gets updated automatically
CREATE OR REPLACE FUNCTION update_modified_column()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at = now();
    RETURN NEW;
END;
$$ language 'plpgsql';

-- Create triggers for the tables
CREATE TRIGGER update_blood_banks_modtime
BEFORE UPDATE ON blood_banks
FOR EACH ROW
EXECUTE FUNCTION update_modified_column();

CREATE TRIGGER update_realtime_locations_modtime
BEFORE UPDATE ON realtime_locations
FOR EACH ROW
EXECUTE FUNCTION update_modified_column();

-- Function to find nearby blood banks based on location
CREATE OR REPLACE FUNCTION find_nearby_blood_banks(
  lat NUMERIC,
  lng NUMERIC,
  radius_km NUMERIC DEFAULT 20
)
RETURNS SETOF blood_banks AS $$
BEGIN
  RETURN QUERY
  SELECT bb.*
  FROM blood_banks bb
  WHERE 
    bb.status = 'active' AND
    bb.latitude IS NOT NULL AND 
    bb.longitude IS NOT NULL AND
    (6371 * acos(cos(radians(lat)) * 
      cos(radians(bb.latitude)) * 
      cos(radians(bb.longitude) - radians(lng)) + 
      sin(radians(lat)) * 
      sin(radians(bb.latitude))
    )) <= radius_km
  ORDER BY 
    (6371 * acos(cos(radians(lat)) * 
      cos(radians(bb.latitude)) * 
      cos(radians(bb.longitude) - radians(lng)) + 
      sin(radians(lat)) * 
      sin(radians(bb.latitude))
    )) ASC
  LIMIT 20;
END;
$$ LANGUAGE plpgsql;

-- Enable Row Level Security
ALTER TABLE blood_banks ENABLE ROW LEVEL SECURITY;
ALTER TABLE blood_inventory ENABLE ROW LEVEL SECURITY;
ALTER TABLE realtime_locations ENABLE ROW LEVEL SECURITY;

-- Set up RLS policies
-- Blood banks can be viewed by anyone
CREATE POLICY blood_banks_select_policy ON blood_banks
  FOR SELECT USING (true);

-- Only authenticated users can view blood inventory
CREATE POLICY blood_inventory_select_policy ON blood_inventory
  FOR SELECT USING (auth.role() = 'authenticated');

-- Users can insert/update their own location data
CREATE POLICY realtime_locations_insert_policy ON realtime_locations
  FOR INSERT WITH CHECK (auth.uid() = user_id);

CREATE POLICY realtime_locations_update_policy ON realtime_locations
  FOR UPDATE USING (auth.uid() = user_id);

-- Users can view their own location data and publicly available entities
CREATE POLICY realtime_locations_select_policy ON realtime_locations
  FOR SELECT USING (
    auth.uid() = user_id OR 
    entity_type = 'blood_bank' OR
    (entity_type = 'donor' AND EXISTS (
      SELECT 1 FROM donors d 
      WHERE d.id = entity_id AND d.is_available = true
    ))
  );

-- Create function to update donor location in real-time
CREATE OR REPLACE FUNCTION update_donor_location(
  p_donor_id UUID,
  p_latitude NUMERIC,
  p_longitude NUMERIC,
  p_accuracy NUMERIC DEFAULT NULL
)
RETURNS VOID AS $$
DECLARE
  v_user_id UUID;
BEGIN
  -- Get the user ID for this donor
  SELECT user_id INTO v_user_id FROM donors WHERE id = p_donor_id;
  
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Donor not found';
  END IF;
  
  -- Update the donor's coordinates
  UPDATE donors 
  SET 
    latitude = p_latitude,
    longitude = p_longitude,
    updated_at = now()
  WHERE id = p_donor_id;
  
  -- Insert or update real-time location
  INSERT INTO realtime_locations (
    user_id,
    entity_type,
    entity_id,
    latitude,
    longitude,
    accuracy,
    last_updated
  ) VALUES (
    v_user_id,
    'donor',
    p_donor_id,
    p_latitude,
    p_longitude,
    p_accuracy,
    now()
  )
  ON CONFLICT (user_id, entity_type)
  DO UPDATE SET
    latitude = p_latitude,
    longitude = p_longitude,
    accuracy = p_accuracy,
    last_updated = now();
END;
$$ LANGUAGE plpgsql;

-- Grant execute privileges
GRANT EXECUTE ON FUNCTION update_donor_location(UUID, NUMERIC, NUMERIC, NUMERIC) TO authenticated;
GRANT EXECUTE ON FUNCTION find_nearby_blood_banks(NUMERIC, NUMERIC, NUMERIC) TO authenticated; 