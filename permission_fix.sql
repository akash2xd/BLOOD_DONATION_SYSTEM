-- Permission error fix for donation verification
-- This script removes the foreign key constraint that causes the permission error

-- 1. First, check if the verified_by column has a foreign key constraint
DO $$
DECLARE
  constraint_name TEXT;
BEGIN
  -- Check for any constraints on verified_by column
  SELECT tc.constraint_name INTO constraint_name
  FROM information_schema.table_constraints tc
  JOIN information_schema.constraint_column_usage AS ccu USING (constraint_schema, constraint_name)
  WHERE tc.constraint_type = 'FOREIGN KEY'
    AND tc.table_schema = 'public'
    AND tc.table_name = 'donation_history'
    AND ccu.column_name = 'verified_by';
  
  -- If there's a constraint, drop it
  IF constraint_name IS NOT NULL THEN
    EXECUTE 'ALTER TABLE public.donation_history DROP CONSTRAINT ' || constraint_name;
    RAISE NOTICE 'Dropped foreign key constraint % on verified_by column', constraint_name;
  ELSE
    RAISE NOTICE 'No foreign key constraint found on verified_by column';
  END IF;
END $$;

-- 2. Drop and recreate the verified_by column without the foreign key
DO $$
DECLARE
  column_exists BOOLEAN;
BEGIN
  -- Check if verified_by column exists
  SELECT EXISTS (
    SELECT FROM information_schema.columns 
    WHERE table_schema = 'public' 
    AND table_name = 'donation_history' 
    AND column_name = 'verified_by'
  ) INTO column_exists;
  
  -- If column exists, recreate it without the foreign key
  IF column_exists THEN
    -- First create a temporary column to store the values
    ALTER TABLE public.donation_history ADD COLUMN verified_by_temp UUID;
    UPDATE public.donation_history SET verified_by_temp = verified_by;
    
    -- Drop the original column
    ALTER TABLE public.donation_history DROP COLUMN verified_by;
    
    -- Create a new column without the foreign key
    ALTER TABLE public.donation_history ADD COLUMN verified_by UUID;
    
    -- Restore values
    UPDATE public.donation_history SET verified_by = verified_by_temp;
    
    -- Drop the temporary column
    ALTER TABLE public.donation_history DROP COLUMN verified_by_temp;
    
    RAISE NOTICE 'Recreated verified_by column without foreign key constraint';
  ELSE
    -- If column doesn't exist, create it without the foreign key
    ALTER TABLE public.donation_history ADD COLUMN verified_by UUID;
    RAISE NOTICE 'Added verified_by column without foreign key constraint';
  END IF;
END $$;

-- 3. Drop all versions of verify_hospital_donation function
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
    RAISE NOTICE 'Dropped another verify_hospital_donation function';
  END LOOP;
END $$;

-- 4. Create simplified verify_hospital_donation function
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
BEGIN
  -- Update the donation record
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

  -- If donation is completed, update donation history
  IF p_status = 'completed' AND v_donor_id IS NOT NULL THEN
    -- Simple insert without any conditional columns logic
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
    
    -- Update donor status and metrics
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
    
    -- Update donor rewards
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
      RAISE NOTICE 'Donor rewards update failed: %', SQLERRM;
    END;
  END IF;
  
  RETURN FOUND;
END;
$$ LANGUAGE plpgsql;

-- 5. Grant execute permissions
GRANT EXECUTE ON FUNCTION verify_hospital_donation(UUID, TEXT, UUID, TEXT, TEXT, INTEGER) TO authenticated; 