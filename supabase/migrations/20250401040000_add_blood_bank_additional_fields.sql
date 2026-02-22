-- Add additional fields to blood_banks table
ALTER TABLE blood_banks
ADD COLUMN IF NOT EXISTS phone VARCHAR(20),
ADD COLUMN IF NOT EXISTS website VARCHAR(255),
ADD COLUMN IF NOT EXISTS operating_hours TEXT,
ADD COLUMN IF NOT EXISTS latitude DOUBLE PRECISION,
ADD COLUMN IF NOT EXISTS longitude DOUBLE PRECISION;

-- Add check constraints
ALTER TABLE blood_banks
ADD CONSTRAINT blood_banks_phone_check 
CHECK (phone ~ '^\+?[\d\s-]{10,}$'),
ADD CONSTRAINT blood_banks_website_check 
CHECK (website ~ '^https?://.*' OR website = '');

-- Add indexes for geolocation queries
-- Using a standard index instead of PostGIS-specific function
CREATE INDEX IF NOT EXISTS idx_blood_banks_latitude 
ON blood_banks (latitude);

CREATE INDEX IF NOT EXISTS idx_blood_banks_longitude 
ON blood_banks (longitude);

-- Update RLS policies to include new fields
DROP POLICY IF EXISTS "Allow authenticated users to create blood banks" ON blood_banks;
CREATE POLICY "Allow authenticated users to create blood banks"
ON blood_banks FOR INSERT
TO authenticated
WITH CHECK (
  name IS NOT NULL AND
  address IS NOT NULL AND
  email IS NOT NULL AND
  latitude IS NOT NULL AND
  longitude IS NOT NULL
);

-- Add comment to explain the purpose of new fields
COMMENT ON COLUMN blood_banks.phone IS 'Additional contact number for the blood bank';
COMMENT ON COLUMN blood_banks.website IS 'Official website URL of the blood bank';
COMMENT ON COLUMN blood_banks.operating_hours IS 'Operating hours of the blood bank';
COMMENT ON COLUMN blood_banks.latitude IS 'Geographical latitude of the blood bank location';
COMMENT ON COLUMN blood_banks.longitude IS 'Geographical longitude of the blood bank location'; 