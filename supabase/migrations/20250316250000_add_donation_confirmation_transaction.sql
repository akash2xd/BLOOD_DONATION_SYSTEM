-- Create a function to handle donation confirmation in a transaction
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
BEGIN
  -- Get donor's blood type
  SELECT blood_type INTO v_donor_blood_type
  FROM donors
  WHERE id = p_donor_id;

  IF v_donor_blood_type IS NULL THEN
    RAISE EXCEPTION 'Donor not found';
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

  -- Update donor status
  UPDATE donors
  SET 
    last_donation_date = NOW(),
    next_eligible_date = NOW() + INTERVAL '90 days',
    is_available = false,
    status = 'inactive',
    total_donations = COALESCE(total_donations, 0) + 1,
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
    COALESCE(dr.lifetime_donations, 0) + 1,
    CASE
      WHEN COALESCE(dr.lifetime_donations, 0) + 1 >= 20 THEN 'platinum'
      WHEN COALESCE(dr.lifetime_donations, 0) + 1 >= 10 THEN 'gold'
      WHEN COALESCE(dr.lifetime_donations, 0) + 1 >= 5 THEN 'silver'
      ELSE 'bronze'
    END,
    CASE
      WHEN COALESCE(dr.lifetime_donations, 0) = 0 THEN
        jsonb_build_array(
          jsonb_build_object(
            'id', 'first_donation',
            'title', 'First Time Donor',
            'description', 'Completed your first blood donation',
            'date_earned', NOW(),
            'icon', 'star'
          )
        )
      WHEN COALESCE(dr.lifetime_donations, 0) = 4 THEN
        COALESCE(dr.achievements, '[]'::jsonb) || 
        jsonb_build_object(
          'id', 'regular_donor',
          'title', 'Regular Donor',
          'description', 'Completed 5 blood donations',
          'date_earned', NOW(),
          'icon', 'star'
        )
      WHEN COALESCE(dr.lifetime_donations, 0) = 9 THEN
        COALESCE(dr.achievements, '[]'::jsonb) || 
        jsonb_build_object(
          'id', 'dedicated_donor',
          'title', 'Dedicated Donor',
          'description', 'Completed 10 blood donations',
          'date_earned', NOW(),
          'icon', 'star'
        )
      WHEN COALESCE(dr.lifetime_donations, 0) = 19 THEN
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
        WHEN donor_rewards.lifetime_donations + 1 IN (1, 5, 10, 20) THEN EXCLUDED.achievements
        ELSE donor_rewards.achievements
      END,
    updated_at = EXCLUDED.updated_at;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Grant execute permission to authenticated users
GRANT EXECUTE ON FUNCTION handle_donation_confirmation(UUID, UUID, INTEGER, TEXT, TEXT) TO authenticated; 