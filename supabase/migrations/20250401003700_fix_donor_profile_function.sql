-- Fix the donor profile function to properly handle emergency_requests.patient_name column

-- First, check if the patient_name column exists in emergency_requests 
DO $$
DECLARE
    column_exists BOOLEAN;
BEGIN
    SELECT EXISTS (
        SELECT 1 
        FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'emergency_requests' 
        AND column_name = 'patient_name'
    ) INTO column_exists;
    
    -- If column doesn't exist, add it
    IF NOT column_exists THEN
        ALTER TABLE emergency_requests ADD COLUMN patient_name TEXT;
    END IF;
END$$;

-- Drop the existing function before recreating it
DROP FUNCTION IF EXISTS get_donor_profile_data(UUID);

-- Create the fixed function that handles the patient_name column safely
CREATE OR REPLACE FUNCTION get_donor_profile_data(p_user_id UUID)
RETURNS TABLE (
  donor_id UUID,
  blood_type TEXT,
  total_donations INTEGER,
  last_donation_date TIMESTAMPTZ,
  next_eligible_date TIMESTAMPTZ,
  is_available BOOLEAN,
  status TEXT,
  points INTEGER,
  lifetime_donations INTEGER,
  current_tier TEXT,
  achievements JSONB,
  donation_history JSONB
) AS $$
DECLARE
    v_donor_exists BOOLEAN;
BEGIN
    -- First check if the user has a donor profile
    SELECT EXISTS (
        SELECT 1 FROM donors WHERE user_id = p_user_id
    ) INTO v_donor_exists;
    
    -- Only continue if the user has a donor profile
    IF v_donor_exists THEN
        RETURN QUERY
        WITH donor_data AS (
            SELECT 
              d.id as donor_id,
              d.blood_type,
              d.total_donations,
              d.last_donation_date,
              d.next_eligible_date,
              d.is_available,
              d.status,
              COALESCE(dr.points, 0) as points,
              COALESCE(dr.lifetime_donations, 0) as lifetime_donations,
              COALESCE(dr.current_tier, 'bronze') as current_tier,
              COALESCE(dr.achievements, '[]'::jsonb) as achievements
            FROM donors d
            LEFT JOIN donor_rewards dr ON dr.donor_id = d.id
            WHERE d.user_id = p_user_id
        ),
        history_data AS (
            SELECT 
              jsonb_agg(
                jsonb_build_object(
                  'id', bd.id,
                  'donation_date', bd.donation_date,
                  'blood_type', bd.blood_type,
                  'units_donated', bd.units_donated,
                  'hospital_name', bd.hospital_name,
                  'hospital_address', bd.hospital_address,
                  'patient_name', COALESCE(bd.patient_name, 'Anonymous Patient'),
                  'points_earned', bd.points_earned,
                  'verification_status', bd.verification_status,
                  'donor_confirmed', bd.donor_confirmed,
                  'recipient_confirmed', bd.recipient_confirmed
                )
                ORDER BY bd.donation_date DESC
              ) as donation_history
            FROM blood_donations bd
            JOIN donor_data d ON d.donor_id = bd.donor_id
        )
        SELECT
            d.donor_id,
            d.blood_type,
            d.total_donations,
            d.last_donation_date,
            d.next_eligible_date,
            d.is_available,
            d.status,
            d.points,
            d.lifetime_donations,
            d.current_tier,
            d.achievements,
            COALESCE(h.donation_history, '[]'::jsonb) as donation_history
        FROM donor_data d
        LEFT JOIN history_data h ON true;
    ELSE
        -- Return an empty result if the user is not a donor
        RETURN;
    END IF;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Also add patient_name to blood_donations table if it doesn't exist
DO $$
DECLARE
    column_exists BOOLEAN;
BEGIN
    SELECT EXISTS (
        SELECT 1 
        FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'blood_donations' 
        AND column_name = 'patient_name'
    ) INTO column_exists;
    
    -- If column doesn't exist, add it
    IF NOT column_exists THEN
        ALTER TABLE blood_donations ADD COLUMN patient_name TEXT;
    END IF;
END$$;

-- Grant execute permission to authenticated users
GRANT EXECUTE ON FUNCTION get_donor_profile_data(UUID) TO authenticated; 