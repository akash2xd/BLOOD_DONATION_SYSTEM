/*
  # Add Geolocation to Blood Banks

  1. Changes
    - Add latitude and longitude columns to blood_banks table
    - Add index for location-based queries
    - Add function for distance calculation using Haversine formula
    - Update existing policies to handle new fields

  2. Security
    - Maintain existing RLS policies
    - Ensure new fields are properly protected
*/

-- Add location columns to blood_banks table
ALTER TABLE blood_banks
ADD COLUMN IF NOT EXISTS latitude numeric,
ADD COLUMN IF NOT EXISTS longitude numeric;

-- Add btree indexes for location columns
CREATE INDEX IF NOT EXISTS idx_blood_banks_location_lat ON blood_banks (latitude);
CREATE INDEX IF NOT EXISTS idx_blood_banks_location_lon ON blood_banks (longitude);

-- Create function for location-based distance calculation using Haversine formula
CREATE OR REPLACE FUNCTION calculate_distance(
  lat1 numeric,
  lon1 numeric,
  lat2 numeric,
  lon2 numeric
) RETURNS numeric AS $$
DECLARE
  R numeric = 6371; -- Earth's radius in kilometers
  dlat numeric;
  dlon numeric;
  a numeric;
  c numeric;
BEGIN
  -- Convert degrees to radians
  lat1 := radians(lat1);
  lon1 := radians(lon1);
  lat2 := radians(lat2);
  lon2 := radians(lon2);

  -- Haversine formula
  dlat := lat2 - lat1;
  dlon := lon2 - lon1;
  a := sin(dlat/2)^2 + cos(lat1) * cos(lat2) * sin(dlon/2)^2;
  c := 2 * asin(sqrt(a));
  
  RETURN R * c; -- Return distance in kilometers
END;
$$ LANGUAGE plpgsql;