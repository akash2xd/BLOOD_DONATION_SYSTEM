-- Comprehensive fix for the "column reference achievements is ambiguous" error
-- This script inspects the table structure and ensures no ambiguous references exist

-- 1. First, let's check the structure of the donors table to confirm if achievements column exists
DO $$
DECLARE
  column_exists BOOLEAN;
BEGIN
  SELECT EXISTS (
    SELECT FROM information_schema.columns 
    WHERE table_schema = 'public' 
    AND table_name = 'donors' 
    AND column_name = 'achievements'
  ) INTO column_exists;
  
  IF column_exists THEN
    RAISE NOTICE 'The achievements column exists in the donors table';
  ELSE
    RAISE NOTICE 'The achievements column does NOT exist in the donors table';
  END IF;
END $$;

-- 2. Create the schema if it doesn't exist
CREATE SCHEMA IF NOT EXISTS donation_system;

-- 3. Completely drop ALL versions of the functions to ensure a clean slate
DO $$
DECLARE
  func_exists BOOLEAN;
BEGIN
  -- Drop all versions of verify_donation in donation_system schema
  LOOP
    SELECT EXISTS (
      SELECT FROM pg_proc p
      JOIN pg_namespace n ON n.oid = p.pronamespace
      WHERE n.nspname = 'donation_system' AND p.proname = 'verify_donation'
    ) INTO func_exists;
    
    EXIT WHEN NOT func_exists;
    
    EXECUTE 'DROP FUNCTION donation_system.verify_donation CASCADE';
    RAISE NOTICE 'Dropped a version of donation_system.verify_donation';
  END LOOP;
  
  -- Drop all versions of verify_hospital_donation in public schema
  LOOP
    SELECT EXISTS (
      SELECT FROM pg_proc p
      JOIN pg_namespace n ON n.oid = p.pronamespace
      WHERE n.nspname = 'public' AND p.proname = 'verify_hospital_donation'
    ) INTO func_exists;
    
    EXIT WHEN NOT func_exists;
    
    EXECUTE 'DROP FUNCTION public.verify_hospital_donation CASCADE';
    RAISE NOTICE 'Dropped a version of public.verify_hospital_donation';
  END LOOP;
END $$;

-- 4. Create clean versions of the functions with no achievement references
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
  -- No local variable named achievements to avoid ambiguity
BEGIN
  -- Explicitly use table aliases for all columns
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
  UPDATE public.hospital_donations AS hd
  SET 
    status = p_status,
    verified_by = p_verifier_id,
    verified_at = NOW(),
    blood_group_after_test = COALESCE(p_blood_group_test, hd.blood_group_after_test),
    notes = CASE WHEN p_notes IS NOT NULL THEN
                COALESCE(hd.notes, '') || E'\n' || p_notes
            ELSE 
                hd.notes
            END,
    units_donated = COALESCE(p_units, hd.units_donated, 1),
    updated_at = NOW()
  WHERE hd.id = p_donation_id;
  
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
      recipient_name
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
      v_hospital_name
    );
    
    -- Update donor data with explicit table aliasing and no references to achievements
    UPDATE public.donors AS d
    SET 
      last_donation_date = v_donation_date,
      is_available = FALSE,
      status = 'cooldown',
      next_eligible_date = v_donation_date + INTERVAL '90 days',
      donation_points = COALESCE(d.donation_points, 0) + (p_units * 100),
      total_donations = COALESCE(d.total_donations, 0) + p_units,
      updated_at = NOW()
    WHERE d.id = v_donor_id;
    
    -- Update donor rewards with explicit table aliasing
    BEGIN
      WITH donor_totals AS (
        SELECT 
          COUNT(*) AS donation_count
        FROM public.donation_history dh
        WHERE dh.donor_id = v_donor_id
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

-- Create the public wrapper function with clean parameters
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

-- Grant permissions
GRANT EXECUTE ON FUNCTION donation_system.verify_donation(UUID, TEXT, UUID, TEXT, TEXT, INTEGER) TO authenticated;
GRANT EXECUTE ON FUNCTION public.verify_hospital_donation(UUID, TEXT, UUID, TEXT, TEXT, INTEGER) TO authenticated; 