-- Fix for function parameter name error
-- This script fixes the "cannot change name of input parameter" error

-- 1. First, explicitly drop the function
DO $$
BEGIN
  -- Drop the get_scheduled_donations function if it exists
  DROP FUNCTION IF EXISTS donation_system.get_scheduled_donations(UUID);
  DROP FUNCTION IF EXISTS public.get_hospital_scheduled_donations(UUID);
END $$;

-- 2. Now recreate the function with the desired parameter name
CREATE OR REPLACE FUNCTION donation_system.get_scheduled_donations(p_hospital_id UUID)
RETURNS TABLE (
  id UUID,
  donor_id UUID,
  donor_name TEXT,
  donor_blood_group TEXT, 
  donation_date TIMESTAMP WITH TIME ZONE,
  slot_time TEXT,
  status TEXT,
  verified_by UUID,
  verified_at TIMESTAMP WITH TIME ZONE,
  units_donated INTEGER,
  blood_group_after_test TEXT,
  notes TEXT
) AS $$
BEGIN
  RETURN QUERY
  SELECT 
    hd.id,
    hd.donor_id,
    d.first_name || ' ' || d.last_name AS donor_name,
    d.blood_type AS donor_blood_group,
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
    hd.notes
  FROM 
    public.hospital_donations hd
  JOIN
    public.donors d ON hd.donor_id = d.id
  WHERE 
    hd.hospital_id = p_hospital_id
  ORDER BY
    hd.donation_date DESC, hd.slot_time ASC;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- 3. Create the wrapper in public schema
CREATE OR REPLACE FUNCTION public.get_hospital_scheduled_donations(p_hospital_id UUID)
RETURNS TABLE (
  id UUID,
  donor_id UUID,
  donor_name TEXT,
  donor_blood_group TEXT, 
  donation_date TIMESTAMP WITH TIME ZONE,
  slot_time TEXT,
  status TEXT,
  verified_by UUID,
  verified_at TIMESTAMP WITH TIME ZONE,
  units_donated INTEGER,
  blood_group_after_test TEXT,
  notes TEXT
) AS $$
BEGIN
  RETURN QUERY
  SELECT * FROM donation_system.get_scheduled_donations(p_hospital_id);
END;
$$ LANGUAGE plpgsql;

-- 4. Grant execute permissions
GRANT EXECUTE ON FUNCTION donation_system.get_scheduled_donations(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_hospital_scheduled_donations(UUID) TO authenticated; 