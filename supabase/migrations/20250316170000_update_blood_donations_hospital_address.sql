-- Make hospital_address nullable
ALTER TABLE blood_donations
ALTER COLUMN hospital_address DROP NOT NULL;

-- Update existing records to have hospital address from emergency requests
UPDATE blood_donations bd
SET hospital_address = er.hospital_address
FROM emergency_requests er
WHERE bd.request_id = er.id
AND bd.hospital_address IS NULL; 