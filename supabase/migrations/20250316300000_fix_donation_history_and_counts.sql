-- Create a function to handle donation confirmation in a transaction (with donation history)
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
    points_earned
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
    p_units_donated * 100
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

-- Create comment to explain distinction
COMMENT ON COLUMN donors.total_donations IS 'Total blood units donated by the donor over their lifetime';
COMMENT ON COLUMN donor_rewards.lifetime_donations IS 'Count of donations made by the donor';

-- Update the dashboard function to reflect the correct column descriptions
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
BEGIN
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
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Grant execute permission to authenticated users
GRANT EXECUTE ON FUNCTION get_donor_profile_data(UUID) TO authenticated; 