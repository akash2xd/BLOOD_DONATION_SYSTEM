-- Ultimate robust fix for verify_hospital_donation
-- This script addresses issues with both permissions and variable binding

-- 1. Ensure all necessary columns exist
DO $$
BEGIN
  -- Add donation_type if it doesn't exist
  IF NOT EXISTS (
    SELECT FROM information_schema.columns 
    WHERE table_schema = 'public' 
    AND table_name = 'donation_history' 
    AND column_name = 'donation_type'
  ) THEN
    ALTER TABLE public.donation_history ADD COLUMN donation_type TEXT DEFAULT 'hospital';
    RAISE NOTICE 'Added donation_type column';
  END IF;

  -- Add facility_name if it doesn't exist
  IF NOT EXISTS (
    SELECT FROM information_schema.columns 
    WHERE table_schema = 'public' 
    AND table_name = 'donation_history' 
    AND column_name = 'facility_name'
  ) THEN
    ALTER TABLE public.donation_history ADD COLUMN facility_name TEXT;
    RAISE NOTICE 'Added facility_name column';
  END IF;

  -- Add verified_by if it doesn't exist - NO foreign key constraints
  IF NOT EXISTS (
    SELECT FROM information_schema.columns 
    WHERE table_schema = 'public' 
    AND table_name = 'donation_history' 
    AND column_name = 'verified_by'
  ) THEN
    ALTER TABLE public.donation_history ADD COLUMN verified_by UUID;
    RAISE NOTICE 'Added verified_by column';
  END IF;

  -- Add verified_at if it doesn't exist
  IF NOT EXISTS (
    SELECT FROM information_schema.columns 
    WHERE table_schema = 'public' 
    AND table_name = 'donation_history' 
    AND column_name = 'verified_at'
  ) THEN
    ALTER TABLE public.donation_history ADD COLUMN verified_at TIMESTAMP WITH TIME ZONE DEFAULT NOW();
    RAISE NOTICE 'Added verified_at column';
  END IF;
END $$;

-- 2. Ensure hospital_donations constraint is fixed
DO $$
BEGIN
  ALTER TABLE public.hospital_donations 
  DROP CONSTRAINT IF EXISTS hospital_donations_status_check;
  
  ALTER TABLE public.hospital_donations 
  ADD CONSTRAINT hospital_donations_status_check
  CHECK (status IN ('pending', 'scheduled', 'confirmed', 'completed', 'cancelled', 'no_show', 'rejected'));
  
  RAISE NOTICE 'Updated hospital_donations_status_check constraint';
END $$;

-- 3. Drop any problematic triggers and constraints
DO $$
DECLARE
  constraint_name TEXT;
BEGIN
  DROP TRIGGER IF EXISTS update_donor_after_donation_verification ON hospital_donations;
  DROP FUNCTION IF EXISTS update_donor_after_donation_verification() CASCADE;
  
  -- Check for any constraints on verified_by column
  FOR constraint_name IN (
    SELECT tc.constraint_name
    FROM information_schema.table_constraints tc
    JOIN information_schema.constraint_column_usage AS ccu USING (constraint_schema, constraint_name)
    WHERE tc.constraint_type = 'FOREIGN KEY'
      AND tc.table_schema = 'public'
      AND tc.table_name = 'donation_history'
      AND ccu.column_name = 'verified_by'
  ) LOOP
    EXECUTE 'ALTER TABLE public.donation_history DROP CONSTRAINT ' || constraint_name;
    RAISE NOTICE 'Dropped foreign key constraint % on verified_by column', constraint_name;
  END LOOP;
  
  RAISE NOTICE 'Removed potentially problematic triggers and constraints';
END $$;

-- 4. Drop all versions of verify_hospital_donation function
DO $$
DECLARE
  func_exists BOOLEAN;
BEGIN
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
    RAISE NOTICE 'Dropped verify_hospital_donation function';
  END LOOP;
END $$;

-- 5. Create ultra-simplified verify_hospital_donation function
CREATE OR REPLACE FUNCTION verify_hospital_donation(
  p_donation_id UUID,
  p_status TEXT,
  p_verified_by UUID,
  p_blood_group_after_test TEXT DEFAULT NULL,
  p_notes TEXT DEFAULT NULL,
  p_units_donated INTEGER DEFAULT 1
)
RETURNS BOOLEAN AS $$
#variable_conflict use_variable
DECLARE
  donor_id UUID;
  donation_date TIMESTAMP WITH TIME ZONE;
  blood_type TEXT;
  hospital_id UUID;
  hospital_name TEXT;
BEGIN
  -- Step 1: Get all the information we need from the hospital_donations table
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
  FROM hospital_donations hd
  JOIN donors d ON hd.donor_id = d.id
  JOIN hospitals h ON hd.hospital_id = h.id
  WHERE hd.id = p_donation_id;
  
  -- Make sure we found the donation
  IF donor_id IS NULL THEN
    RAISE NOTICE 'Donation with ID % not found', p_donation_id;
    RETURN FALSE;
  END IF;
  
  -- Step 2: Update the donation record (separate from getting the info)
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
  WHERE id = p_donation_id;
  
  -- Step 3: If donation is completed, update donation history with explicit column values
  IF p_status = 'completed' THEN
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
      p_units_donated,
      p_units_donated * 100,
      p_verified_by,
      NOW()
    );
    
    -- Step 4: Update donor with the correct column names
    UPDATE public.donors
    SET 
      last_donation_date = donation_date,
      is_available = FALSE,
      status = 'cooldown',
      next_eligible_date = donation_date + INTERVAL '90 days',
      donation_points = COALESCE(donation_points, 0) + (p_units_donated * 100),
      total_donations = COALESCE(total_donations, 0) + p_units_donated,
      updated_at = NOW()
    WHERE id = donor_id;
    
    -- Step 5: Update donor rewards
    BEGIN
      WITH donor_totals AS (
        SELECT 
          SUM(units_donated) AS total_units,
          COUNT(*) AS donation_count
        FROM donation_history
        WHERE donation_history.donor_id = verify_hospital_donation.donor_id
      )
      INSERT INTO public.donor_rewards (
        donor_id, 
        points, 
        lifetime_donations,
        current_tier,
        updated_at
      )
      SELECT
        verify_hospital_donation.donor_id,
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
      RAISE NOTICE 'Donor rewards update failed: %', SQLERRM;
    END;
  END IF;
  
  RETURN TRUE;
END;
$$ LANGUAGE plpgsql;

-- 6. Grant execute permissions
GRANT EXECUTE ON FUNCTION verify_hospital_donation(UUID, TEXT, UUID, TEXT, TEXT, INTEGER) TO authenticated;

-- 7. Create or replace the simplified get_hospital_scheduled_donations function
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
    hospital_donations hd
  JOIN
    donors d ON hd.donor_id = d.id
  WHERE 
    hd.hospital_id = p_hospital_id
  ORDER BY
    hd.donation_date DESC, hd.slot_time ASC;
END;
$$ LANGUAGE plpgsql;

-- 8. Grant execute permissions for the get function
GRANT EXECUTE ON FUNCTION get_hospital_scheduled_donations(UUID) TO authenticated; 