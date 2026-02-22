-- Isolated Fix: Create a completely isolated version of the verification function
-- This approach creates a new schema to isolate the function from permission issues

-- 1. Create a dedicated schema for donation functions
CREATE SCHEMA IF NOT EXISTS donation_system;

-- 2. Ensure required columns exist
DO $$
BEGIN
  -- Add columns to donation_history if they don't exist
  IF NOT EXISTS (
    SELECT FROM information_schema.columns 
    WHERE table_schema = 'public' 
    AND table_name = 'donation_history' 
    AND column_name = 'donation_type'
  ) THEN
    ALTER TABLE public.donation_history ADD COLUMN donation_type TEXT DEFAULT 'hospital';
  END IF;

  IF NOT EXISTS (
    SELECT FROM information_schema.columns 
    WHERE table_schema = 'public' 
    AND table_name = 'donation_history' 
    AND column_name = 'facility_name'
  ) THEN
    ALTER TABLE public.donation_history ADD COLUMN facility_name TEXT;
  END IF;

  IF NOT EXISTS (
    SELECT FROM information_schema.columns 
    WHERE table_schema = 'public' 
    AND table_name = 'donation_history' 
    AND column_name = 'verified_by'
  ) THEN
    -- Create verified_by without any foreign key constraint
    ALTER TABLE public.donation_history ADD COLUMN verified_by UUID;
  END IF;

  IF NOT EXISTS (
    SELECT FROM information_schema.columns 
    WHERE table_schema = 'public' 
    AND table_name = 'donation_history' 
    AND column_name = 'verified_at'
  ) THEN
    ALTER TABLE public.donation_history ADD COLUMN verified_at TIMESTAMP WITH TIME ZONE DEFAULT NOW();
  END IF;
END $$;

-- 3. Drop any existing verify_hospital_donation functions
DO $$
DECLARE
  func_exists BOOLEAN;
BEGIN
  -- Drop any possible versions with explicit parameter lists
  DROP FUNCTION IF EXISTS public.verify_hospital_donation(UUID, TEXT, UUID);
  DROP FUNCTION IF EXISTS public.verify_hospital_donation(UUID, TEXT, UUID, TEXT);
  DROP FUNCTION IF EXISTS public.verify_hospital_donation(UUID, TEXT, UUID, TEXT, TEXT);
  DROP FUNCTION IF EXISTS public.verify_hospital_donation(UUID, TEXT, UUID, TEXT, TEXT, INTEGER);
  DROP FUNCTION IF EXISTS donation_system.verify_hospital_donation(UUID, TEXT, UUID, TEXT, TEXT, INTEGER);
  
  -- Loop to drop any remaining functions with the same name
  LOOP
    SELECT EXISTS (
      SELECT 1 FROM pg_proc 
      WHERE proname = 'verify_hospital_donation'
      AND pronamespace = (SELECT oid FROM pg_namespace WHERE nspname = 'public')
    ) INTO func_exists;
    
    EXIT WHEN NOT func_exists;
    
    EXECUTE 'DROP FUNCTION public.verify_hospital_donation CASCADE';
  END LOOP;
END $$;

-- 4. Create a simpler hospital_donations_verify function in the isolated schema
-- This function does not rely on auth.users for anything
CREATE OR REPLACE FUNCTION donation_system.verify_donation(
  donation_id UUID,
  status TEXT,
  verifier_id UUID,
  blood_group_test TEXT DEFAULT NULL,
  notes TEXT DEFAULT NULL,
  units INTEGER DEFAULT 1
)
RETURNS BOOLEAN AS $$
DECLARE
  donor_id UUID;
  donation_date TIMESTAMP WITH TIME ZONE;
  blood_type TEXT;
  hospital_id UUID;
  hospital_name TEXT;
BEGIN
  -- First get all the data we need
  SELECT 
    hd.donor_id,
    hd.donation_date,
    COALESCE(hd.blood_group_after_test, d.blood_type),
    hd.hospital_id,
    h.name
  INTO 
    donor_id,
    donation_date,
    blood_type,
    hospital_id,
    hospital_name
  FROM public.hospital_donations hd
  JOIN public.donors d ON hd.donor_id = d.id
  JOIN public.hospitals h ON hd.hospital_id = h.id
  WHERE hd.id = donation_id;
  
  -- Check if we found the donation
  IF donor_id IS NULL THEN
    RETURN FALSE;
  END IF;
  
  -- Update the donation record
  UPDATE public.hospital_donations
  SET 
    status = verify_donation.status,
    verified_by = verifier_id,
    verified_at = NOW(),
    blood_group_after_test = COALESCE(blood_group_test, blood_group_after_test),
    notes = CASE WHEN notes IS NOT NULL THEN 
                COALESCE(hospital_donations.notes, '') || E'\n' || notes
            ELSE 
                hospital_donations.notes 
            END,
    units_donated = COALESCE(units, units_donated, 1),
    updated_at = NOW()
  WHERE id = donation_id;
  
  -- Insert into donation history if completed
  IF status = 'completed' THEN
    -- Insert directly without any triggers or complex logic
    INSERT INTO public.donation_history (
      donor_id,
      donation_date,
      blood_type,
      donation_type,
      facility_id,
      facility_name,
      hospital_id,
      units_donated,
      points_earned,
      verified_by,
      verified_at
    ) VALUES (
      donor_id,
      donation_date,
      blood_type,
      'hospital',
      hospital_id,
      hospital_name,
      hospital_id,
      units,
      units * 100,
      verifier_id,
      NOW()
    );
    
    -- Update donor data
    UPDATE public.donors
    SET 
      last_donation_date = donation_date,
      is_available = FALSE,
      status = 'cooldown',
      next_eligible_date = donation_date + INTERVAL '90 days',
      donation_points = COALESCE(donation_points, 0) + (units * 100),
      total_donations = COALESCE(total_donations, 0) + units,
      updated_at = NOW()
    WHERE id = donor_id;
    
    -- Update donor rewards
    BEGIN
      WITH donor_totals AS (
        SELECT 
          COUNT(*) AS donation_count
        FROM public.donation_history
        WHERE donor_id = verify_donation.donor_id
      )
      INSERT INTO public.donor_rewards (
        donor_id, 
        points, 
        lifetime_donations,
        current_tier,
        updated_at
      )
      SELECT
        verify_donation.donor_id,
        (units * 100), 
        COALESCE(donation_count, 1),
        CASE
          WHEN COALESCE(donation_count, 0) >= 20 THEN 'platinum'
          WHEN COALESCE(donation_count, 0) >= 10 THEN 'gold'
          WHEN COALESCE(donation_count, 0) >= 5 THEN 'silver'
          ELSE 'bronze'
        END,
        NOW()
      FROM donor_totals
      ON CONFLICT (donor_id) 
      DO UPDATE SET
        points = donor_rewards.points + (units * 100),
        lifetime_donations = EXCLUDED.lifetime_donations,
        current_tier = EXCLUDED.current_tier,
        updated_at = NOW();
    EXCEPTION WHEN OTHERS THEN
      -- Continue even if donor rewards update fails
      NULL;
    END;
  END IF;
  
  RETURN TRUE;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- 5. Now create a simple wrapper in the public schema that calls our isolated function
CREATE OR REPLACE FUNCTION public.verify_hospital_donation(
  p_donation_id UUID,
  p_status TEXT,
  p_verified_by UUID,
  p_blood_group_after_test TEXT DEFAULT NULL,
  p_notes TEXT DEFAULT NULL,
  p_units_donated INTEGER DEFAULT 1
)
RETURNS BOOLEAN AS $$
BEGIN
  -- Simply call the isolated function that has elevated permissions
  RETURN donation_system.verify_donation(
    p_donation_id,
    p_status,
    p_verified_by,
    p_blood_group_after_test,
    p_notes,
    p_units_donated
  );
END;
$$ LANGUAGE plpgsql;

-- 6. Grant execute permissions 
GRANT USAGE ON SCHEMA donation_system TO authenticated;
GRANT EXECUTE ON FUNCTION donation_system.verify_donation(UUID, TEXT, UUID, TEXT, TEXT, INTEGER) TO authenticated;
GRANT EXECUTE ON FUNCTION public.verify_hospital_donation(UUID, TEXT, UUID, TEXT, TEXT, INTEGER) TO authenticated;

-- 7. Also update get_hospital_scheduled_donations for consistency
CREATE OR REPLACE FUNCTION donation_system.get_scheduled_donations(hospital_id UUID)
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
    hd.hospital_id = get_scheduled_donations.hospital_id
  ORDER BY
    hd.donation_date DESC, hd.slot_time ASC;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- 8. Create a wrapper for the get function too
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

-- 9. Grant execute permissions for the get function
GRANT EXECUTE ON FUNCTION donation_system.get_scheduled_donations(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_hospital_scheduled_donations(UUID) TO authenticated; 