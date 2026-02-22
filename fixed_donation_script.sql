-- Fixed comprehensive SQL script for donation system
-- Run this SQL in the Supabase SQL Editor to fix all issues

-- 1. Check and fix the donation_history table structure
DO $$
DECLARE
  column_exists BOOLEAN;
BEGIN
  -- Check if donation_type column exists in donation_history table
  SELECT EXISTS (
    SELECT FROM information_schema.columns 
    WHERE table_schema = 'public' 
    AND table_name = 'donation_history' 
    AND column_name = 'donation_type'
  ) INTO column_exists;
  
  -- If donation_type column doesn't exist, add it
  IF NOT column_exists THEN
    RAISE NOTICE 'Adding donation_type column to donation_history table';
    ALTER TABLE public.donation_history 
    ADD COLUMN donation_type TEXT DEFAULT 'hospital';
  ELSE
    RAISE NOTICE 'donation_type column already exists in donation_history table';
  END IF;
END $$;

-- 2. Fix the hospital_donations_status_check constraint to include 'pending'
DO $$
BEGIN
  RAISE NOTICE 'Updating hospital_donations_status_check constraint';
  -- Drop and recreate the constraint to include 'pending'
  ALTER TABLE public.hospital_donations 
  DROP CONSTRAINT IF EXISTS hospital_donations_status_check;
  
  ALTER TABLE public.hospital_donations 
  ADD CONSTRAINT hospital_donations_status_check
  CHECK (status IN ('pending', 'scheduled', 'confirmed', 'completed', 'cancelled', 'no_show', 'rejected'));
END $$;

-- 3. Drop ALL versions of the verify_hospital_donation function 
DO $$
DECLARE
  func_exists BOOLEAN;
BEGIN
  RAISE NOTICE 'Removing all versions of verify_hospital_donation function';
  -- Drop any possible versions with explicit parameter lists
  DROP FUNCTION IF EXISTS verify_hospital_donation(UUID, TEXT, UUID);
  DROP FUNCTION IF EXISTS verify_hospital_donation(UUID, TEXT, UUID, TEXT);
  DROP FUNCTION IF EXISTS verify_hospital_donation(UUID, TEXT, UUID, TEXT, TEXT);
  DROP FUNCTION IF EXISTS verify_hospital_donation(UUID, TEXT, UUID, TEXT, TEXT, INTEGER);
  
  -- Try to find any other versions we might have missed
  LOOP
    SELECT EXISTS (
      SELECT 1 FROM pg_proc 
      WHERE proname = 'verify_hospital_donation'
    ) INTO func_exists;
    
    EXIT WHEN NOT func_exists;
    
    EXECUTE 'DROP FUNCTION verify_hospital_donation CASCADE';
    RAISE NOTICE 'Dropped another verify_hospital_donation function';
  END LOOP;
END $$;

-- 4. Fix the get_hospital_scheduled_donations function
DROP FUNCTION IF EXISTS get_hospital_scheduled_donations(UUID);

CREATE OR REPLACE FUNCTION get_hospital_scheduled_donations(p_hospital_id UUID)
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
    d.blood_type AS donor_blood_group, -- Use the blood_type from donors table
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
    hospital_donations hd
  JOIN
    donors d ON hd.donor_id = d.id
  WHERE 
    hd.hospital_id = p_hospital_id
  ORDER BY
    hd.donation_date DESC, hd.slot_time ASC;
END;
$$ LANGUAGE plpgsql;

-- 5. Create the fixed verify_hospital_donation function
CREATE OR REPLACE FUNCTION verify_hospital_donation(
  p_donation_id UUID,
  p_status TEXT,
  p_verified_by UUID,
  p_blood_group_after_test TEXT DEFAULT NULL,
  p_notes TEXT DEFAULT NULL,
  p_units_donated INTEGER DEFAULT 1
)
RETURNS BOOLEAN AS $$
DECLARE
  v_donor_id UUID;
  v_donation_date TIMESTAMP WITH TIME ZONE;
  v_blood_type TEXT;
  v_hospital_id UUID;
  v_hospital_name TEXT;
  v_donor_name TEXT;
  v_column_exists BOOLEAN;
BEGIN
  -- Step 1: Update the donation record with units donated
  UPDATE public.hospital_donations
  SET 
    status = p_status,
    verified_by = p_verified_by,
    verified_at = NOW(),
    blood_group_after_test = COALESCE(p_blood_group_after_test, blood_group_after_test),
    notes = CASE WHEN p_notes IS NOT NULL THEN 
                COALESCE(notes, '') || E'\n' || p_notes
            ELSE 
                notes 
            END,
    units_donated = COALESCE(p_units_donated, units_donated, 1),
    updated_at = NOW()
  WHERE id = p_donation_id
  RETURNING 
    donor_id, 
    donation_date, 
    COALESCE(blood_group_after_test, (SELECT blood_type FROM donors WHERE id = donor_id)) AS blood_type,
    hospital_id,
    (SELECT name FROM hospitals WHERE id = hospital_id) AS hospital_name
  INTO 
    v_donor_id, 
    v_donation_date, 
    v_blood_type,
    v_hospital_id,
    v_hospital_name;

  -- Get donor name for history
  SELECT first_name || ' ' || last_name INTO v_donor_name
  FROM donors
  WHERE id = v_donor_id;
  
  -- Step 2: If donation is completed, update donation history
  IF p_status = 'completed' AND v_donor_id IS NOT NULL THEN
    -- Check if donation_type column exists
    SELECT EXISTS (
      SELECT FROM information_schema.columns 
      WHERE table_schema = 'public' 
      AND table_name = 'donation_history' 
      AND column_name = 'donation_type'
    ) INTO v_column_exists;
    
    -- Create dynamic SQL to insert into donation_history with or without the donation_type column
    IF v_column_exists THEN
      -- Insert with donation_type column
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
        v_donor_id,
        v_donation_date,
        v_blood_type,
        'hospital',
        v_hospital_id,
        v_hospital_name,
        v_hospital_id,
        p_units_donated,
        p_units_donated * 100,
        p_verified_by,
        NOW()
      );
    ELSE
      -- Insert without donation_type column
      INSERT INTO public.donation_history (
        donor_id,
        donation_date,
        blood_type,
        facility_id,
        facility_name,
        hospital_id,
        units_donated,
        points_earned,
        verified_by,
        verified_at
      ) VALUES (
        v_donor_id,
        v_donation_date,
        v_blood_type,
        v_hospital_id,
        v_hospital_name,
        v_hospital_id,
        p_units_donated,
        p_units_donated * 100,
        p_verified_by,
        NOW()
      );
    END IF;
    
    -- Step 3: Update donor with the correct column names
    UPDATE public.donors AS d
    SET 
      last_donation_date = v_donation_date,
      is_available = FALSE,
      status = 'cooldown',
      next_eligible_date = v_donation_date + INTERVAL '90 days',
      donation_points = COALESCE(d.donation_points, 0) + (p_units_donated * 100),
      total_donations = COALESCE(d.total_donations, 0) + p_units_donated,
      updated_at = NOW()
    WHERE d.id = v_donor_id;
    
    -- Step 4: Update donor rewards
    BEGIN
      WITH donor_totals AS (
        SELECT 
          SUM(units_donated) AS total_units,
          COUNT(*) AS donation_count
        FROM donation_history
        WHERE donor_id = v_donor_id
      )
      INSERT INTO public.donor_rewards (
        donor_id, 
        points, 
        lifetime_donations,
        current_tier,
        updated_at
      )
      SELECT
        v_donor_id, 
        (p_units_donated * 100), 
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
        points = donor_rewards.points + (p_units_donated * 100),
        lifetime_donations = EXCLUDED.lifetime_donations,
        current_tier = EXCLUDED.current_tier,
        updated_at = NOW();
    EXCEPTION WHEN OTHERS THEN
      -- Continue even if donor rewards update fails
      NULL;
    END;
  END IF;
  
  RETURN FOUND;
END;
$$ LANGUAGE plpgsql;

-- 6. Grant execute permissions for both functions
GRANT EXECUTE ON FUNCTION get_hospital_scheduled_donations(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION verify_hospital_donation(UUID, TEXT, UUID, TEXT, TEXT, INTEGER) TO authenticated; 