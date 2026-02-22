-- Fix for hospital dashboard not showing scheduled donations
-- Run this in the Supabase SQL Editor to apply the fix

-- First, drop the existing function
DROP FUNCTION IF EXISTS get_hospital_scheduled_donations(UUID);

-- Create an updated version of the function that properly merges scheduled_donations and hospital_donations
CREATE OR REPLACE FUNCTION get_hospital_scheduled_donations(p_hospital_id UUID)
RETURNS TABLE (
  id UUID,
  donor_id UUID,
  donor_name TEXT,
  blood_type TEXT,
  donation_date TIMESTAMP WITH TIME ZONE,
  slot_time TEXT,
  status TEXT,
  verified_by UUID,
  verified_at TIMESTAMP WITH TIME ZONE,
  units_donated INTEGER,
  blood_group_after_test TEXT,
  blood_group_before_test TEXT,
  notes TEXT,
  slot_id UUID,
  needs_blood_test BOOLEAN
) AS $$
BEGIN
  -- First, get all donations directly from hospital_donations
  RETURN QUERY
  SELECT 
    hd.id,
    hd.donor_id,
    d.first_name || ' ' || d.last_name AS donor_name,
    d.blood_type,
    hd.donation_date,
    CASE 
      WHEN hd.slot_time IS NOT NULL THEN hd.slot_time::TEXT 
      ELSE COALESCE(to_char(hd.donation_date, 'HH24:MI:SS'), '00:00:00')
    END AS slot_time,
    hd.status,
    hd.verified_by,
    hd.verified_at,
    COALESCE(hd.units_donated, 1) AS units_donated,
    hd.blood_group_after_test,
    hd.blood_group_before_test,
    hd.notes,
    hd.slot_id,
    COALESCE(hd.needs_blood_test, 
      CASE 
        WHEN hd.status = 'completed' AND hd.blood_group_after_test IS NULL AND (d.blood_type IS NULL OR d.blood_type = 'Unknown') 
        THEN TRUE 
        ELSE FALSE 
      END
    ) AS needs_blood_test
  FROM 
    hospital_donations hd
  JOIN
    donors d ON hd.donor_id = d.id
  WHERE 
    hd.hospital_id = p_hospital_id
    
  UNION ALL
  
  -- Then get all scheduled donations that haven't been transferred to hospital_donations yet
  SELECT 
    sd.id,
    sd.donor_id,
    d.first_name || ' ' || d.last_name AS donor_name,
    d.blood_type,
    sd.scheduled_date AS donation_date,
    COALESCE(sd.slot_time::TEXT, 
      CASE 
        WHEN hds.start_time IS NOT NULL THEN hds.start_time::TEXT
        ELSE '09:00:00'
      END
    ) AS slot_time,
    'scheduled' AS status,
    NULL AS verified_by,
    NULL AS verified_at,
    NULL AS units_donated,
    NULL AS blood_group_after_test,
    d.blood_type AS blood_group_before_test,
    sd.notes,
    sd.slot_id,
    COALESCE(d.needs_blood_test, FALSE) AS needs_blood_test
  FROM 
    scheduled_donations sd
  JOIN
    donors d ON sd.donor_id = d.id
  LEFT JOIN
    hospital_donation_slots hds ON sd.slot_id = hds.id
  WHERE 
    sd.facility_id = p_hospital_id
    AND sd.facility_type = 'hospital'
    -- Only include scheduled donations that don't have a corresponding hospital_donation entry
    AND NOT EXISTS (
      SELECT 1 FROM hospital_donations hd 
      WHERE hd.donor_id = sd.donor_id 
      AND hd.donation_date::date = sd.scheduled_date::date
      AND hd.hospital_id = p_hospital_id
    )
    
  ORDER BY
    donation_date DESC, slot_time ASC;
END;
$$ LANGUAGE plpgsql;

-- Grant execute permissions for the function
GRANT EXECUTE ON FUNCTION get_hospital_scheduled_donations(UUID) TO authenticated;

-- Additionally, add a trigger to ensure hospital_donations contains all scheduled donations
-- This helps keep the tables in sync
CREATE OR REPLACE FUNCTION sync_scheduled_to_hospital_donations()
RETURNS TRIGGER AS $$
BEGIN
  -- For new scheduled donations to hospitals, create a corresponding entry in hospital_donations
  IF (NEW.facility_type = 'hospital') THEN
    -- Insert into hospital_donations if an entry doesn't already exist
    INSERT INTO hospital_donations (
      donor_id, 
      hospital_id, 
      donation_date, 
      slot_time, 
      status,
      notes,
      slot_id,
      blood_group_before_test
    )
    SELECT 
      NEW.donor_id,
      NEW.facility_id,
      NEW.scheduled_date,
      NEW.slot_time,
      'scheduled',
      NEW.notes,
      NEW.slot_id,
      (SELECT blood_type FROM donors WHERE id = NEW.donor_id)
    WHERE NOT EXISTS (
      SELECT 1 FROM hospital_donations 
      WHERE donor_id = NEW.donor_id 
      AND hospital_id = NEW.facility_id
      AND donation_date::date = NEW.scheduled_date::date
    );
  END IF;
  
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- Drop the trigger if it exists
DROP TRIGGER IF EXISTS scheduled_donation_hospital_sync ON scheduled_donations;

-- Create the trigger
CREATE TRIGGER scheduled_donation_hospital_sync
AFTER INSERT OR UPDATE ON scheduled_donations
FOR EACH ROW
EXECUTE FUNCTION sync_scheduled_to_hospital_donations();

-- Update existing scheduled donations to ensure they appear in hospital_donations
INSERT INTO hospital_donations (
  donor_id, 
  hospital_id, 
  donation_date, 
  slot_time, 
  status,
  notes,
  slot_id,
  blood_group_before_test
)
SELECT 
  sd.donor_id,
  sd.facility_id,
  sd.scheduled_date,
  sd.slot_time,
  'scheduled',
  sd.notes,
  sd.slot_id,
  d.blood_type
FROM 
  scheduled_donations sd
JOIN
  donors d ON sd.donor_id = d.id
WHERE 
  sd.facility_type = 'hospital'
  AND NOT EXISTS (
    SELECT 1 FROM hospital_donations hd 
    WHERE hd.donor_id = sd.donor_id 
    AND hd.hospital_id = sd.facility_id
    AND hd.donation_date::date = sd.scheduled_date::date
  );

-- Add an index to improve query performance
CREATE INDEX IF NOT EXISTS idx_hospital_donations_hospital_id_date ON hospital_donations (hospital_id, donation_date);
CREATE INDEX IF NOT EXISTS idx_scheduled_donations_facility ON scheduled_donations (facility_id, facility_type); 