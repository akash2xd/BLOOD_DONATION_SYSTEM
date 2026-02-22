-- Create function to update donor after donation
CREATE OR REPLACE FUNCTION update_donor_after_donation(
  donor_id UUID,
  donation_date TIMESTAMPTZ,
  points_earned INTEGER
)
RETURNS void AS $$
BEGIN
  -- Update donor status
  UPDATE donors
  SET
    last_donation_date = donation_date,
    next_eligible_date = donation_date + INTERVAL '90 days',
    total_donations = COALESCE(total_donations, 0) + 1,
    donation_points = COALESCE(donation_points, 0) + points_earned,
    is_available = false,
    status = 'inactive',
    updated_at = NOW()
  WHERE id = donor_id;

  -- Update donor rewards
  INSERT INTO donor_rewards (
    donor_id,
    points,
    lifetime_donations,
    current_tier,
    achievements
  )
  SELECT
    donor_id,
    COALESCE(points, 0) + points_earned,
    COALESCE(lifetime_donations, 0) + 1,
    CASE
      WHEN COALESCE(lifetime_donations, 0) + 1 >= 20 THEN 'platinum'::text
      WHEN COALESCE(lifetime_donations, 0) + 1 >= 10 THEN 'gold'::text
      WHEN COALESCE(lifetime_donations, 0) + 1 >= 5 THEN 'silver'::text
      ELSE 'bronze'::text
    END,
    CASE
      WHEN COALESCE(lifetime_donations, 0) = 0 THEN
        jsonb_build_array(
          jsonb_build_object(
            'id', 'first_donation',
            'title', 'First Time Donor',
            'description', 'Completed your first blood donation',
            'date_earned', NOW()
          )
        )
      WHEN COALESCE(lifetime_donations, 0) = 4 THEN
        COALESCE(achievements, '[]'::jsonb) || 
        jsonb_build_object(
          'id', 'regular_donor',
          'title', 'Regular Donor',
          'description', 'Completed 5 blood donations',
          'date_earned', NOW()
        )
      ELSE
        COALESCE(achievements, '[]'::jsonb)
    END
  FROM donor_rewards
  WHERE donor_rewards.donor_id = update_donor_after_donation.donor_id
  ON CONFLICT (donor_id)
  DO UPDATE SET
    points = EXCLUDED.points,
    lifetime_donations = EXCLUDED.lifetime_donations,
    current_tier = EXCLUDED.current_tier,
    achievements = EXCLUDED.achievements,
    updated_at = NOW();
END;
$$ LANGUAGE plpgsql;

-- Grant execute permission to authenticated users
GRANT EXECUTE ON FUNCTION update_donor_after_donation(UUID, TIMESTAMPTZ, INTEGER) TO authenticated; 