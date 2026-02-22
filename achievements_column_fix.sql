-- Fix for the ambiguous "achievements" column reference in verify_donation function
-- This script updates the function to properly qualify all column references

-- Drop the functions to recreate them
DO $$
BEGIN
  DROP FUNCTION IF EXISTS donation_system.verify_donation(UUID, TEXT, UUID, TEXT, TEXT, INTEGER);
  DROP FUNCTION IF EXISTS public.verify_hospital_donation(UUID, TEXT, UUID, TEXT, TEXT, INTEGER);
END $$;

-- Create an updated version of the verify_donation function that handles all required columns
-- with properly qualified column references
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
  v_achievements TEXT[];
BEGIN
  -- First get all the data we need with explicit table aliases for all columns
  SELECT 
    hd.donor_id,
    hd.donation_date,
    COALESCE(hd.blood_group_after_test, d.blood_type),
    hd.hospital_id,
    h.name,
    hd.id,  -- We'll use the hospital_donation id as the request_id
    d.achievements  -- Explicitly select donor achievements with table alias
  INTO 
    v_donor_id,
    v_donation_date,
    v_blood_type,
    v_hospital_id,
    v_hospital_name,
    v_request_id,
    v_achievements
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
    
    -- Update donor data - using explicit variable reference for achievements
    UPDATE public.donors AS d
    SET 
      last_donation_date = v_donation_date,
      is_available = FALSE,
      status = 'cooldown',
      next_eligible_date = v_donation_date + INTERVAL '90 days',
      donation_points = COALESCE(d.donation_points, 0) + (p_units * 100),
      total_donations = COALESCE(d.total_donations, 0) + p_units,
      -- Store achievements in local variable to avoid ambiguity
      achievements = CASE 
        WHEN v_achievements IS NULL THEN 
          ARRAY['first_donation']::TEXT[]
        WHEN NOT (v_achievements @> ARRAY['first_donation']::TEXT[]) THEN 
          v_achievements || 'first_donation'::TEXT
        ELSE 
          v_achievements
      END,
      updated_at = NOW()
    WHERE d.id = v_donor_id;
    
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

-- Create the public wrapper function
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