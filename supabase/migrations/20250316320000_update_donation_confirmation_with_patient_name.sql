-- Drop the existing function
DROP FUNCTION IF EXISTS handle_donation_confirmation(UUID, UUID, INTEGER, TEXT, TEXT);

-- Create the updated function with patient name handling
CREATE OR REPLACE FUNCTION handle_donation_confirmation(
  p_request_id UUID,
  p_donor_id UUID,
  p_units_donated INTEGER,
  p_hospital_name TEXT,
  p_hospital_address TEXT
)
RETURNS void AS $$
DECLARE
  v_donor_blood_type TEXT;
  v_patient_name TEXT;
  v_total_units INTEGER; -- Total units donated
  v_donation_count INTEGER; -- Count of donations
BEGIN
  -- Get donor's blood type
  SELECT blood_type INTO v_donor_blood_type
  FROM donors
  WHERE id = p_donor_id;

  IF v_donor_blood_type IS NULL THEN
    RAISE EXCEPTION 'Donor not found';
  END IF;
  
  -- Get patient name from emergency request
  SELECT patient_name INTO v_patient_name
  FROM emergency_requests
  WHERE id = p_request_id;

  IF v_patient_name IS NULL THEN
    RAISE EXCEPTION 'Patient name not found in emergency request';
  END IF;

  -- Update emergency request status
  UPDATE emergency_requests
  SET 
    status = 'fulfilled',
    fulfilled_by = p_donor_id,
    fulfilled_at = NOW()
  WHERE id = p_request_id;

  -- Update donor response status
  UPDATE donor_responses
  SET 
    status = 'accepted',
    accepted_at = NOW()
  WHERE request_id = p_request_id
  AND donor_id = p_donor_id;

  -- Add to blood donations
  INSERT INTO blood_donations (
    donor_id,
    request_id,
    donation_date,
    units_donated,
    blood_type,
    hospital_name,
    hospital_address,
    verification_status,
    donor_confirmed,
    recipient_confirmed,
    points_earned,
    patient_name -- Add patient name
  )
  VALUES (
    p_donor_id,
    p_request_id,
    NOW(),
    p_units_donated,
    v_donor_blood_type,
    p_hospital_name,
    p_hospital_address,
    'verified',
    true,
    true,
    p_units_donated * 100,
    v_patient_name -- Include patient name
  );
  
  -- Add to donation history
  INSERT INTO donation_history (
    donor_id,
    request_id,
    donation_date,
    blood_type,
    recipient_name,
    points_earned
  )
  VALUES (
    p_donor_id,
    p_request_id,
    NOW(),
    v_donor_blood_type,
    v_patient_name,
    p_units_donated * 100
  );

  -- Calculate total units donated
  SELECT COALESCE(SUM(units_donated), 0)
  INTO v_total_units
  FROM blood_donations
  WHERE donor_id = p_donor_id AND verification_status = 'verified';
  
  -- Calculate total donation count
  SELECT COUNT(*)
  INTO v_donation_count
  FROM blood_donations
  WHERE donor_id = p_donor_id AND verification_status = 'verified';

  -- Update donor status
  UPDATE donors
  SET 
    last_donation_date = NOW(),
    next_eligible_date = NOW() + INTERVAL '90 days',
    is_available = false,
    status = 'inactive',
    total_donations = v_total_units, -- Total units, not count
    donation_points = COALESCE(donation_points, 0) + (p_units_donated * 100),
    updated_at = NOW()
  WHERE id = p_donor_id;

  -- Update or insert donor rewards
  INSERT INTO donor_rewards (
    donor_id,
    points,
    lifetime_donations,
    current_tier,
    achievements,
    updated_at
  )
  SELECT
    p_donor_id,
    COALESCE(dr.points, 0) + (p_units_donated * 100),
    v_donation_count, -- Number of donations, not units
    CASE
      WHEN v_donation_count >= 20 THEN 'platinum'
      WHEN v_donation_count >= 10 THEN 'gold'
      WHEN v_donation_count >= 5 THEN 'silver'
      ELSE 'bronze'
    END,
    CASE
      WHEN v_donation_count = 1 THEN
        jsonb_build_array(
          jsonb_build_object(
            'id', 'first_donation',
            'title', 'First Time Donor',
            'description', 'Completed your first blood donation',
            'date_earned', NOW(),
            'icon', 'star'
          )
        )
      WHEN v_donation_count = 5 THEN
        COALESCE(dr.achievements, '[]'::jsonb) || 
        jsonb_build_object(
          'id', 'regular_donor',
          'title', 'Regular Donor',
          'description', 'Completed 5 blood donations',
          'date_earned', NOW(),
          'icon', 'star'
        )
      WHEN v_donation_count = 10 THEN
        COALESCE(dr.achievements, '[]'::jsonb) || 
        jsonb_build_object(
          'id', 'dedicated_donor',
          'title', 'Dedicated Donor',
          'description', 'Completed 10 blood donations',
          'date_earned', NOW(),
          'icon', 'star'
        )
      WHEN v_donation_count = 20 THEN
        COALESCE(dr.achievements, '[]'::jsonb) || 
        jsonb_build_object(
          'id', 'platinum_donor',
          'title', 'Platinum Donor',
          'description', 'Completed 20 blood donations',
          'date_earned', NOW(),
          'icon', 'star'
        )
      ELSE
        COALESCE(dr.achievements, '[]'::jsonb)
    END,
    NOW()
  FROM (
    SELECT * FROM donor_rewards WHERE donor_id = p_donor_id
  ) dr
  ON CONFLICT (donor_id) DO UPDATE
  SET
    points = EXCLUDED.points,
    lifetime_donations = EXCLUDED.lifetime_donations,
    current_tier = EXCLUDED.current_tier,
    achievements = 
      CASE
        WHEN donor_rewards.lifetime_donations != EXCLUDED.lifetime_donations AND 
             EXCLUDED.lifetime_donations IN (1, 5, 10, 20) 
        THEN EXCLUDED.achievements
        ELSE donor_rewards.achievements
      END,
    updated_at = EXCLUDED.updated_at;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Grant execute permission to authenticated users
GRANT EXECUTE ON FUNCTION handle_donation_confirmation(UUID, UUID, INTEGER, TEXT, TEXT) TO authenticated;

-- If needed, add patient_name column to blood_donations table if it doesn't exist
DO $$ 
BEGIN
  IF NOT EXISTS (
    SELECT 1 
    FROM information_schema.columns 
    WHERE table_name = 'blood_donations' 
    AND column_name = 'patient_name'
  ) THEN
    ALTER TABLE blood_donations ADD COLUMN patient_name TEXT;
    
    -- Update existing records with patient name from emergency requests
    UPDATE blood_donations bd
    SET patient_name = er.patient_name
    FROM emergency_requests er
    WHERE bd.request_id = er.id
    AND bd.patient_name IS NULL;
  END IF;
END $$; 