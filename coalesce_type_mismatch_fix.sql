-- Fix for "COALESCE types text[] and jsonb cannot be matched" error
-- This script checks the actual data type of achievements column and adjusts the function logic

-- 1. First check the actual data type of the achievements column
DO $$
DECLARE
  column_type TEXT;
BEGIN
  SELECT data_type 
  FROM information_schema.columns 
  WHERE table_schema = 'public' 
  AND table_name = 'donor_rewards' 
  AND column_name = 'achievements'
  INTO column_type;
  
  IF column_type IS NULL THEN
    RAISE NOTICE 'The achievements column does not exist in donor_rewards table. Adding it as JSONB.';
    EXECUTE 'ALTER TABLE public.donor_rewards ADD COLUMN achievements JSONB DEFAULT NULL';
  ELSE
    RAISE NOTICE 'The achievements column exists in donor_rewards table with type: %', column_type;
    
    -- If the column exists but is of wrong type, alter it
    IF column_type = 'ARRAY' THEN
      RAISE NOTICE 'Converting achievements column from ARRAY to JSONB';
      -- Create a new column, copy data with conversion, drop old column, rename new column
      EXECUTE 'ALTER TABLE public.donor_rewards ADD COLUMN achievements_jsonb JSONB DEFAULT NULL';
      EXECUTE 'UPDATE public.donor_rewards SET achievements_jsonb = COALESCE(to_jsonb(achievements), ''[]''::jsonb)';
      EXECUTE 'ALTER TABLE public.donor_rewards DROP COLUMN achievements';
      EXECUTE 'ALTER TABLE public.donor_rewards RENAME COLUMN achievements_jsonb TO achievements';
    END IF;
  END IF;
END $$;

-- 2. Now drop the functions to recreate them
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

-- 3. Create the schema if it doesn't exist
CREATE SCHEMA IF NOT EXISTS donation_system;

-- 4. Create clean versions of the function handling achievements as JSONB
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
  -- Get all the data we need with explicit table aliases
  SELECT 
    hd.donor_id,
    hd.donation_date,
    COALESCE(hd.blood_group_after_test, d.blood_type),
    hd.hospital_id,
    h.name,
    hd.id  -- Use hospital_donation id as the request_id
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
  
  -- Update the donation record with explicit table aliasing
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
    
    -- Update donor data with explicit table aliasing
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
    
    -- Update donor rewards with explicit table aliasing and proper JSONB handling for achievements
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
        achievements,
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
        '["first_donation"]'::JSONB,  -- Default achievement as JSONB for new entry
        NOW()
      FROM donor_totals
      ON CONFLICT (donor_id) 
      DO UPDATE SET
        points = donor_rewards.points + (p_units * 100),
        lifetime_donations = EXCLUDED.lifetime_donations,
        current_tier = EXCLUDED.current_tier,
        -- Handle achievements as JSONB with proper JSONB operations
        achievements = CASE 
          WHEN donor_rewards.achievements IS NULL THEN 
            '["first_donation"]'::JSONB
          WHEN NOT (donor_rewards.achievements ? 'first_donation') THEN 
            donor_rewards.achievements || '["first_donation"]'::JSONB
          ELSE 
            donor_rewards.achievements
        END,
        updated_at = NOW();
    EXCEPTION WHEN OTHERS THEN
      -- Continue even if donor rewards update fails
      RAISE NOTICE 'Error updating donor_rewards: %', SQLERRM;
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