-- Drop existing function if exists
DROP FUNCTION IF EXISTS update_donor_after_donation(UUID, TIMESTAMPTZ, INTEGER);

-- Create updated function with proper rewards calculation
CREATE OR REPLACE FUNCTION update_donor_after_donation(
  p_donor_id UUID,
  p_donation_date TIMESTAMPTZ,
  p_points_earned INTEGER
)
RETURNS void AS $$
DECLARE
  v_total_donations INTEGER;
  v_total_points INTEGER;
  v_current_tier TEXT;
  v_next_eligible_date TIMESTAMPTZ;
  v_achievements JSONB;
BEGIN
  -- Calculate next eligible date (90 days from donation)
  v_next_eligible_date := p_donation_date + INTERVAL '90 days';

  -- Update donor status
  UPDATE donors
  SET
    last_donation_date = p_donation_date,
    next_eligible_date = v_next_eligible_date,
    total_donations = COALESCE(total_donations, 0) + 1,
    donation_points = COALESCE(donation_points, 0) + p_points_earned,
    is_available = false,
    status = 'inactive',
    updated_at = NOW()
  WHERE id = p_donor_id
  RETURNING total_donations INTO v_total_donations;

  -- Calculate total points and tier
  SELECT 
    COALESCE(points, 0) + p_points_earned,
    COALESCE(achievements, '[]'::jsonb)
  INTO v_total_points, v_achievements
  FROM donor_rewards
  WHERE donor_id = p_donor_id;

  -- Set default values if no existing rewards
  IF v_total_points IS NULL THEN
    v_total_points := p_points_earned;
    v_achievements := '[]'::jsonb;
  END IF;

  -- Determine new tier based on total donations
  v_current_tier := CASE
    WHEN v_total_donations >= 20 THEN 'platinum'
    WHEN v_total_donations >= 10 THEN 'gold'
    WHEN v_total_donations >= 5 THEN 'silver'
    ELSE 'bronze'
  END;

  -- Add first donation achievement if applicable
  IF v_total_donations = 1 THEN
    v_achievements := v_achievements || jsonb_build_object(
      'id', 'first_donation',
      'title', 'First Time Donor',
      'description', 'Completed your first blood donation',
      'date_earned', NOW()
    );
  END IF;

  -- Add regular donor achievement if applicable
  IF v_total_donations = 5 THEN
    v_achievements := v_achievements || jsonb_build_object(
      'id', 'regular_donor',
      'title', 'Regular Donor',
      'description', 'Completed 5 blood donations',
      'date_earned', NOW()
    );
  END IF;

  -- Add gold donor achievement if applicable
  IF v_total_donations = 10 THEN
    v_achievements := v_achievements || jsonb_build_object(
      'id', 'gold_donor',
      'title', 'Gold Donor',
      'description', 'Completed 10 blood donations',
      'date_earned', NOW()
    );
  END IF;

  -- Add platinum donor achievement if applicable
  IF v_total_donations = 20 THEN
    v_achievements := v_achievements || jsonb_build_object(
      'id', 'platinum_donor',
      'title', 'Platinum Donor',
      'description', 'Completed 20 blood donations',
      'date_earned', NOW()
    );
  END IF;

  -- Update or insert donor rewards
  INSERT INTO donor_rewards (
    donor_id,
    points,
    lifetime_donations,
    current_tier,
    achievements,
    updated_at
  ) VALUES (
    p_donor_id,
    v_total_points,
    v_total_donations,
    v_current_tier,
    v_achievements,
    NOW()
  )
  ON CONFLICT (donor_id) DO UPDATE
  SET
    points = EXCLUDED.points,
    lifetime_donations = EXCLUDED.lifetime_donations,
    current_tier = EXCLUDED.current_tier,
    achievements = EXCLUDED.achievements,
    updated_at = EXCLUDED.updated_at;

END;
$$ LANGUAGE plpgsql;

-- Grant execute permission to authenticated users
GRANT EXECUTE ON FUNCTION update_donor_after_donation(UUID, TIMESTAMPTZ, INTEGER) TO authenticated; 