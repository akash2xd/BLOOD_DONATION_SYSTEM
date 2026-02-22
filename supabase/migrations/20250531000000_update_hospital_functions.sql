-- Update get_hospital_scheduled_donations function to include needs_blood_test field

-- First, drop the existing function
DROP FUNCTION IF EXISTS get_hospital_scheduled_donations(UUID);

-- Then recreate the function with the needs_blood_test field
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
  RETURN QUERY
  SELECT 
    hd.id,
    hd.donor_id,
    d.first_name || ' ' || d.last_name AS donor_name,
    d.blood_type,
    hd.donation_date,
    CASE 
      WHEN hd.slot_time IS NOT NULL THEN hd.slot_time::TEXT 
      ELSE to_char(hd.donation_date, 'HH24:MI:SS') 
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
  ORDER BY
    hd.donation_date DESC, hd.slot_time ASC;
END;
$$ LANGUAGE plpgsql;

-- Grant execute permissions for the function
GRANT EXECUTE ON FUNCTION get_hospital_scheduled_donations(UUID) TO authenticated; 