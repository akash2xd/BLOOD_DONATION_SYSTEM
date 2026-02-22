-- Drop existing function if exists
DROP FUNCTION IF EXISTS update_donor_after_donation(UUID, TIMESTAMPTZ, INTEGER);

-- Create function to update donor after donation with fixed donor_id reference
CREATE OR REPLACE FUNCTION update_donor_after_donation(
  p_donor_id UUID,
  p_donation_date TIMESTAMPTZ,
  p_points_earned INTEGER
)
RETURNS void AS $$
BEGIN
  -- Update donor status
  UPDATE donors
  SET
    last_donation_date = p_donation_date,
    next_eligible_date = p_donation_date + INTERVAL '90 days',
    total_donations = COALESCE(total_donations, 0) + 1,
    donation_points = COALESCE(donation_points, 0) + p_points_earned,
    is_available = false,
    status = 'inactive',
    updated_at = NOW()
  WHERE id = p_donor_id;

  -- Update donor rewards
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
    COALESCE(dr.points, 0) + p_points_earned,
    COALESCE(dr.lifetime_donations, 0) + 1,
    CASE
      WHEN COALESCE(dr.lifetime_donations, 0) + 1 >= 20 THEN 'platinum'::text
      WHEN COALESCE(dr.lifetime_donations, 0) + 1 >= 10 THEN 'gold'::text
      WHEN COALESCE(dr.lifetime_donations, 0) + 1 >= 5 THEN 'silver'::text
      ELSE 'bronze'::text
    END,
    CASE
      WHEN NOT EXISTS (SELECT 1 FROM donor_rewards WHERE donor_id = p_donor_id) THEN
        jsonb_build_array(
          jsonb_build_object(
            'id', 'first_donation',
            'title', 'First Time Donor',
            'description', 'Completed your first blood donation',
            'date_earned', NOW()
          )
        )
      WHEN COALESCE(dr.lifetime_donations, 0) = 4 THEN
        COALESCE(dr.achievements, '[]'::jsonb) || 
        jsonb_build_object(
          'id', 'regular_donor',
          'title', 'Regular Donor',
          'description', 'Completed 5 blood donations',
          'date_earned', NOW()
        )
      ELSE
        COALESCE(dr.achievements, '[]'::jsonb)
    END,
    NOW()
  FROM (
    SELECT * FROM donor_rewards WHERE donor_id = p_donor_id
  ) dr
  ON CONFLICT (donor_id) 
  DO UPDATE SET
    points = EXCLUDED.points,
    lifetime_donations = EXCLUDED.lifetime_donations,
    current_tier = EXCLUDED.current_tier,
    achievements = EXCLUDED.achievements,
    updated_at = EXCLUDED.updated_at;
END;
$$ LANGUAGE plpgsql;

-- Grant execute permission to authenticated users
GRANT EXECUTE ON FUNCTION update_donor_after_donation(UUID, TIMESTAMPTZ, INTEGER) TO authenticated; 