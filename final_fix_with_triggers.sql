-- Final comprehensive fix for donation system including trigger fixes
-- Run this SQL in the Supabase SQL Editor to fix all issues

-- 1. Check and fix the donation_history table structure
DO $$
DECLARE
  column_exists_donation_type BOOLEAN;
  column_exists_facility_name BOOLEAN;
  column_exists_verified_by BOOLEAN;
BEGIN
  -- Check if donation_type column exists in donation_history table
  SELECT EXISTS (
    SELECT FROM information_schema.columns 
    WHERE table_schema = 'public' 
    AND table_name = 'donation_history' 
    AND column_name = 'donation_type'
  ) INTO column_exists_donation_type;
  
  -- Check if facility_name column exists in donation_history table
  SELECT EXISTS (
    SELECT FROM information_schema.columns 
    WHERE table_schema = 'public' 
    AND table_name = 'donation_history' 
    AND column_name = 'facility_name'
  ) INTO column_exists_facility_name;
  
  -- Check if verified_by column exists in donation_history table
  SELECT EXISTS (
    SELECT FROM information_schema.columns 
    WHERE table_schema = 'public' 
    AND table_name = 'donation_history' 
    AND column_name = 'verified_by'
  ) INTO column_exists_verified_by;
  
  -- If donation_type column doesn't exist, add it
  IF NOT column_exists_donation_type THEN
    RAISE NOTICE 'Adding donation_type column to donation_history table';
    ALTER TABLE public.donation_history 
    ADD COLUMN donation_type TEXT DEFAULT 'hospital';
  ELSE
    RAISE NOTICE 'donation_type column already exists in donation_history table';
  END IF;
  
  -- If facility_name column doesn't exist, add it
  IF NOT column_exists_facility_name THEN
    RAISE NOTICE 'Adding facility_name column to donation_history table';
    ALTER TABLE public.donation_history 
    ADD COLUMN facility_name TEXT;
  ELSE
    RAISE NOTICE 'facility_name column already exists in donation_history table';
  END IF;
  
  -- If verified_by column doesn't exist, add it
  IF NOT column_exists_verified_by THEN
    RAISE NOTICE 'Adding verified_by column to donation_history table';
    ALTER TABLE public.donation_history 
    ADD COLUMN verified_by UUID REFERENCES auth.users(id);
  ELSE
    RAISE NOTICE 'verified_by column already exists in donation_history table';
  END IF;
END $$;

-- 2. Also check for verified_at column
DO $$
DECLARE
  column_exists_verified_at BOOLEAN;
BEGIN
  -- Check if verified_at column exists in donation_history table
  SELECT EXISTS (
    SELECT FROM information_schema.columns 
    WHERE table_schema = 'public' 
    AND table_name = 'donation_history' 
    AND column_name = 'verified_at'
  ) INTO column_exists_verified_at;
  
  -- If verified_at column doesn't exist, add it
  IF NOT column_exists_verified_at THEN
    RAISE NOTICE 'Adding verified_at column to donation_history table';
    ALTER TABLE public.donation_history 
    ADD COLUMN verified_at TIMESTAMP WITH TIME ZONE DEFAULT NOW();
  ELSE
    RAISE NOTICE 'verified_at column already exists in donation_history table';
  END IF;
END $$;

-- 3. Fix the hospital_donations_status_check constraint to include 'pending'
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

-- 4. Check and fix triggers that reference donor_blood_group
DO $$
DECLARE
  trigger_exists BOOLEAN;
  trigger_name TEXT;
BEGIN
  -- Check if update_donor_after_donation_verification trigger exists
  SELECT EXISTS (
    SELECT FROM pg_trigger
    WHERE tgname = 'update_donor_after_donation_verification'
  ) INTO trigger_exists;
  
  IF trigger_exists THEN
    RAISE NOTICE 'Dropping update_donor_after_donation_verification trigger';
    DROP TRIGGER IF EXISTS update_donor_after_donation_verification ON hospital_donations;
  END IF;
  
  -- Check for any other triggers on hospital_donations
  FOR trigger_name IN (
    SELECT tgname 
    FROM pg_trigger
    WHERE tgrelid = 'public.hospital_donations'::regclass
  ) LOOP
    RAISE NOTICE 'Found trigger on hospital_donations: %', trigger_name;
  END LOOP;
  
  -- Check and drop update_donor_after_donation_verification function
  IF EXISTS (
    SELECT FROM pg_proc 
    WHERE proname = 'update_donor_after_donation_verification'
  ) THEN
    RAISE NOTICE 'Dropping update_donor_after_donation_verification function';
    DROP FUNCTION IF EXISTS update_donor_after_donation_verification() CASCADE;
  END IF;
END $$;

-- 5. Drop ALL versions of the verify_hospital_donation function 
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

-- 6. Fix the get_hospital_scheduled_donations function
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

-- 7. Create the fixed verify_hospital_donation function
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
  v_column_exists_donation_type BOOLEAN;
  v_column_exists_facility_name BOOLEAN;
  v_column_exists_verified_by BOOLEAN;
  v_column_exists_verified_at BOOLEAN;
  sql_stmt TEXT;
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
    -- Check which columns exist
    SELECT EXISTS (
      SELECT FROM information_schema.columns 
      WHERE table_schema = 'public' 
      AND table_name = 'donation_history' 
      AND column_name = 'donation_type'
    ) INTO v_column_exists_donation_type;
    
    SELECT EXISTS (
      SELECT FROM information_schema.columns 
      WHERE table_schema = 'public' 
      AND table_name = 'donation_history' 
      AND column_name = 'facility_name'
    ) INTO v_column_exists_facility_name;
    
    SELECT EXISTS (
      SELECT FROM information_schema.columns 
      WHERE table_schema = 'public' 
      AND table_name = 'donation_history' 
      AND column_name = 'verified_by'
    ) INTO v_column_exists_verified_by;
    
    SELECT EXISTS (
      SELECT FROM information_schema.columns 
      WHERE table_schema = 'public' 
      AND table_name = 'donation_history' 
      AND column_name = 'verified_at'
    ) INTO v_column_exists_verified_at;
    
    -- First, let's add mandatory columns
    sql_stmt := 'INSERT INTO public.donation_history (donor_id, donation_date, blood_type, facility_id, hospital_id, units_donated, points_earned';
    
    -- Add optional columns if they exist
    IF v_column_exists_donation_type THEN
      sql_stmt := sql_stmt || ', donation_type';
    END IF;
    
    IF v_column_exists_facility_name THEN
      sql_stmt := sql_stmt || ', facility_name';
    END IF;
    
    IF v_column_exists_verified_by THEN
      sql_stmt := sql_stmt || ', verified_by';
    END IF;
    
    IF v_column_exists_verified_at THEN
      sql_stmt := sql_stmt || ', verified_at';
    END IF;
    
    -- Close the column list and start the values list
    sql_stmt := sql_stmt || ') VALUES ($1, $2, $3, $4, $5, $6, $7';
    
    -- Add parameter placeholders for optional columns
    DECLARE 
      param_count INTEGER := 7; -- We already have 7 parameters
    BEGIN
      IF v_column_exists_donation_type THEN
        param_count := param_count + 1;
        sql_stmt := sql_stmt || ', $' || param_count;
      END IF;
      
      IF v_column_exists_facility_name THEN
        param_count := param_count + 1;
        sql_stmt := sql_stmt || ', $' || param_count;
      END IF;
      
      IF v_column_exists_verified_by THEN
        param_count := param_count + 1;
        sql_stmt := sql_stmt || ', $' || param_count;
      END IF;
      
      IF v_column_exists_verified_at THEN
        param_count := param_count + 1;
        sql_stmt := sql_stmt || ', $' || param_count;
      END IF;
    END;
    
    -- Close the values list
    sql_stmt := sql_stmt || ')';
    
    -- Execute the dynamic SQL with proper parameter passing
    IF v_column_exists_donation_type AND v_column_exists_facility_name AND v_column_exists_verified_by AND v_column_exists_verified_at THEN
      EXECUTE sql_stmt 
      USING v_donor_id, v_donation_date, v_blood_type, v_hospital_id, v_hospital_id, p_units_donated, (p_units_donated * 100),
            'hospital', v_hospital_name, p_verified_by, NOW();
    ELSIF v_column_exists_donation_type AND v_column_exists_facility_name AND v_column_exists_verified_by AND NOT v_column_exists_verified_at THEN
      EXECUTE sql_stmt 
      USING v_donor_id, v_donation_date, v_blood_type, v_hospital_id, v_hospital_id, p_units_donated, (p_units_donated * 100),
            'hospital', v_hospital_name, p_verified_by;
    ELSIF v_column_exists_donation_type AND v_column_exists_facility_name AND NOT v_column_exists_verified_by AND v_column_exists_verified_at THEN
      EXECUTE sql_stmt 
      USING v_donor_id, v_donation_date, v_blood_type, v_hospital_id, v_hospital_id, p_units_donated, (p_units_donated * 100),
            'hospital', v_hospital_name, NOW();
    ELSIF v_column_exists_donation_type AND NOT v_column_exists_facility_name AND v_column_exists_verified_by AND v_column_exists_verified_at THEN
      EXECUTE sql_stmt 
      USING v_donor_id, v_donation_date, v_blood_type, v_hospital_id, v_hospital_id, p_units_donated, (p_units_donated * 100),
            'hospital', p_verified_by, NOW();
    ELSIF NOT v_column_exists_donation_type AND v_column_exists_facility_name AND v_column_exists_verified_by AND v_column_exists_verified_at THEN
      EXECUTE sql_stmt 
      USING v_donor_id, v_donation_date, v_blood_type, v_hospital_id, v_hospital_id, p_units_donated, (p_units_donated * 100),
            v_hospital_name, p_verified_by, NOW();
    ELSIF v_column_exists_donation_type AND v_column_exists_facility_name AND NOT v_column_exists_verified_by AND NOT v_column_exists_verified_at THEN
      EXECUTE sql_stmt 
      USING v_donor_id, v_donation_date, v_blood_type, v_hospital_id, v_hospital_id, p_units_donated, (p_units_donated * 100),
            'hospital', v_hospital_name;
    ELSIF v_column_exists_donation_type AND NOT v_column_exists_facility_name AND v_column_exists_verified_by AND NOT v_column_exists_verified_at THEN
      EXECUTE sql_stmt 
      USING v_donor_id, v_donation_date, v_blood_type, v_hospital_id, v_hospital_id, p_units_donated, (p_units_donated * 100),
            'hospital', p_verified_by;
    ELSIF v_column_exists_donation_type AND NOT v_column_exists_facility_name AND NOT v_column_exists_verified_by AND v_column_exists_verified_at THEN
      EXECUTE sql_stmt 
      USING v_donor_id, v_donation_date, v_blood_type, v_hospital_id, v_hospital_id, p_units_donated, (p_units_donated * 100),
            'hospital', NOW();
    ELSE
      -- No optional columns
      EXECUTE sql_stmt 
      USING v_donor_id, v_donation_date, v_blood_type, v_hospital_id, v_hospital_id, p_units_donated, (p_units_donated * 100);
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

-- 8. Create an updated trigger function that doesn't rely on donor_blood_group
CREATE OR REPLACE FUNCTION update_donor_after_donation_verification()
RETURNS TRIGGER AS $$
BEGIN
  -- Only run for completed donations
  IF NEW.status = 'completed' AND OLD.status != 'completed' THEN
    -- Get blood type from blood_group_after_test or from the donors table
    DECLARE
      blood_type TEXT;
    BEGIN
      SELECT COALESCE(NEW.blood_group_after_test, d.blood_type)
      INTO blood_type
      FROM donors d
      WHERE d.id = NEW.donor_id;
      
      -- Update donor with the correct column names
      UPDATE public.donors
      SET 
        last_donation_date = NEW.donation_date,
        is_available = FALSE,
        status = 'cooldown',
        next_eligible_date = NEW.donation_date + INTERVAL '90 days',
        donation_points = COALESCE(donation_points, 0) + (COALESCE(NEW.units_donated, 1) * 100),
        total_donations = COALESCE(total_donations, 0) + COALESCE(NEW.units_donated, 1),
        updated_at = NOW()
      WHERE id = NEW.donor_id;
    END;
  END IF;
  
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- 9. Disable the problematic trigger - we'll handle everything in the function instead
-- We only create it again if we need to use it separately
DO $$
BEGIN
  RAISE NOTICE 'NOT recreating the update_donor_after_donation_verification trigger since all logic is in the verify_hospital_donation function';
END $$;

-- 10. Grant execute permissions for both functions
GRANT EXECUTE ON FUNCTION get_hospital_scheduled_donations(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION verify_hospital_donation(UUID, TEXT, UUID, TEXT, TEXT, INTEGER) TO authenticated;
GRANT EXECUTE ON FUNCTION update_donor_after_donation_verification() TO authenticated; 