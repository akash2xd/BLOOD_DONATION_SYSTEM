-- Fix for the recipient_name not-null constraint violation
-- This script updates the function to include both request_id and recipient_name columns

-- 1. Examine the donation_history table structure
DO $$
BEGIN
  -- Check for required columns that are NOT NULL
  IF EXISTS (
    SELECT FROM information_schema.columns 
    WHERE table_schema = 'public' 
    AND table_name = 'donation_history' 
    AND column_name = 'recipient_name'
    AND is_nullable = 'NO'
  ) THEN
    RAISE NOTICE 'recipient_name column exists and is NOT NULL in donation_history table';
  END IF;
END $$;

-- 2. Drop the functions to recreate them
DO $$
BEGIN
  DROP FUNCTION IF EXISTS donation_system.verify_donation(UUID, TEXT, UUID, TEXT, TEXT, INTEGER);
  DROP FUNCTION IF EXISTS public.verify_hospital_donation(UUID, TEXT, UUID, TEXT, TEXT, INTEGER);
END $$;

-- 3. Create an updated version of the verify_donation function that handles all required columns
CREATE OR REPLACE FUNCTION donation_system.verify_donation(
  p_donation_id UUID,
  p_status TEXT,
  p_verifier_id UUID,
  p_blood_group_test TEXT DEFAULT NULL,
  p_notes TEXT DEFAULT NULL,
  p_units INTEGER DEFAULT 1
)
RETURNS BOOLEAN AS $$
DECLARE
  v_donor_id UUID;
  v_donation_date TIMESTAMP WITH TIME ZONE;
  v_blood_type TEXT;
  v_hospital_id UUID;
  v_hospital_name TEXT;
  v_request_id UUID;
BEGIN
  -- First get all the data we need
  SELECT 
    hd.donor_id,
    hd.donation_date,
    COALESCE(hd.blood_group_after_test, d.blood_type),
    hd.hospital_id,
    h.name,
    hd.id  -- We'll use the hospital_donation id as the request_id
  INTO 
    v_donor_id,
    v_donation_date,
    v_blood_type,
    v_hospital_id,
    v_hospital_name,
    v_request_id
  FROM public.hospital_donations hd
  JOIN public.donors d ON hd.donor_id = d.id
  JOIN public.hospitals h ON hd.hospital_id = h.id
  WHERE hd.id = p_donation_id;
  
  -- Check if we found the donation
  IF v_donor_id IS NULL THEN
    RETURN FALSE;
  END IF;
  
  -- Update the donation record with clearly named parameter references
  UPDATE public.hospital_donations
  SET 
    status = p_status,
    verified_by = p_verifier_id,
    verified_at = NOW(),
    blood_group_after_test = COALESCE(p_blood_group_test, blood_group_after_test),
    notes = CASE WHEN p_notes IS NOT NULL THEN
                COALESCE(hospital_donations.notes, '') || E'\n' || p_notes
            ELSE 
                hospital_donations.notes 
            END,
    units_donated = COALESCE(p_units, units_donated, 1),
    updated_at = NOW()
  WHERE id = p_donation_id;
  
  -- Insert into donation history if completed
  IF p_status = 'completed' THEN
    -- Insert directly with all required columns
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
      verified_at,
      request_id,
      recipient_name  -- Added recipient_name column
    ) VALUES (
      v_donor_id,
      v_donation_date,
      v_blood_type,
      'hospital',
      v_hospital_id,
      v_hospital_name,
      v_hospital_id,
      p_units,
      p_units * 100,
      p_verifier_id,
      NOW(),
      v_request_id,
      v_hospital_name  -- Using hospital name as recipient_name for hospital donations
    );
    
    -- Update donor data
    UPDATE public.donors
    SET 
      last_donation_date = v_donation_date,
      is_available = FALSE,
      status = 'cooldown',
      next_eligible_date = v_donation_date + INTERVAL '90 days',
      donation_points = COALESCE(donation_points, 0) + (p_units * 100),
      total_donations = COALESCE(total_donations, 0) + p_units,
      updated_at = NOW()
    WHERE id = v_donor_id;
    
    -- Update donor rewards with clear variable references
    BEGIN
      WITH donor_totals AS (
        SELECT 
          COUNT(*) AS donation_count
        FROM public.donation_history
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
        (p_units * 100), 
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
        points = donor_rewards.points + (p_units * 100),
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

-- 4. Create the public wrapper function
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

-- 5. Grant permissions
GRANT EXECUTE ON FUNCTION donation_system.verify_donation(UUID, TEXT, UUID, TEXT, TEXT, INTEGER) TO authenticated;
GRANT EXECUTE ON FUNCTION public.verify_hospital_donation(UUID, TEXT, UUID, TEXT, TEXT, INTEGER) TO authenticated; 