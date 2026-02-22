/*
  # Add Donation Confirmation Triggers

  1. Changes
    - Add trigger to update donor rewards when a donation is confirmed
    - Add trigger to update donor's next eligible date and total donations
    - Add trigger to update donation history
*/

-- Drop existing triggers and functions
DROP TRIGGER IF EXISTS update_donor_rewards_trigger ON donation_history;
DROP FUNCTION IF EXISTS update_donor_rewards_on_donation();

-- Create function to update donor rewards on donation
CREATE OR REPLACE FUNCTION update_donor_rewards_on_donation()
RETURNS trigger AS $$
DECLARE
  new_points INTEGER;
  new_lifetime_donations INTEGER;
  new_tier TEXT;
  achievements JSONB;
BEGIN
  -- Calculate new values
  SELECT
    COALESCE(points, 0) + NEW.points_earned,
    COALESCE(lifetime_donations, 0) + 1
  INTO
    new_points,
    new_lifetime_donations
  FROM donor_rewards
  WHERE donor_id = NEW.donor_id;

  -- Set default values if no existing record
  IF new_points IS NULL THEN
    new_points := NEW.points_earned;
    new_lifetime_donations := 1;
  END IF;

  -- Calculate new tier
  new_tier := CASE
    WHEN new_lifetime_donations >= 20 THEN 'platinum'
    WHEN new_lifetime_donations >= 10 THEN 'gold'
    WHEN new_lifetime_donations >= 5 THEN 'silver'
    ELSE 'bronze'
  END;

  -- Calculate achievements
  achievements := CASE
    WHEN new_lifetime_donations = 1 THEN
      jsonb_build_array(
        jsonb_build_object(
          'id', 'first_donation',
          'title', 'First Time Donor',
          'description', 'Completed your first blood donation',
          'date_earned', NOW()
        )
      )
    WHEN new_lifetime_donations = 5 THEN
      COALESCE((
        SELECT achievements FROM donor_rewards WHERE donor_id = NEW.donor_id
      ), '[]'::jsonb) ||
      jsonb_build_object(
        'id', 'regular_donor',
        'title', 'Regular Donor',
        'description', 'Completed 5 blood donations',
        'date_earned', NOW()
      )
    ELSE
      COALESCE((
        SELECT achievements FROM donor_rewards WHERE donor_id = NEW.donor_id
      ), '[]'::jsonb)
  END;

  -- Update or insert rewards
  INSERT INTO donor_rewards (
    donor_id,
    points,
    lifetime_donations,
    current_tier,
    achievements,
    updated_at
  ) VALUES (
    NEW.donor_id,
    new_points,
    new_lifetime_donations,
    new_tier,
    achievements,
    NOW()
  )
  ON CONFLICT (donor_id) DO UPDATE
  SET
    points = EXCLUDED.points,
    lifetime_donations = EXCLUDED.lifetime_donations,
    current_tier = EXCLUDED.current_tier,
    achievements = EXCLUDED.achievements,
    updated_at = NOW();

  -- Update donor's next eligible date and total donations
  UPDATE donors
  SET
    last_donation_date = NEW.donation_date,
    next_eligible_date = NEW.donation_date + INTERVAL '90 days',
    total_donations = COALESCE(total_donations, 0) + 1,
    donation_points = COALESCE(donation_points, 0) + NEW.points_earned,
    is_available = false,
    status = 'inactive',
    updated_at = NOW()
  WHERE id = NEW.donor_id;

  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- Create trigger for donation history updates
CREATE TRIGGER update_donor_rewards_trigger
  AFTER INSERT ON donation_history
  FOR EACH ROW
  EXECUTE FUNCTION update_donor_rewards_on_donation();

-- Add policy to allow authenticated users to update donor_rewards
CREATE POLICY "Users can update donor rewards"
  ON donor_rewards
  FOR UPDATE
  TO authenticated
  USING (true)
  WITH CHECK (true);

-- Add policy to allow authenticated users to insert donor rewards
CREATE POLICY "Users can insert donor rewards"
  ON donor_rewards
  FOR INSERT
  TO authenticated
  WITH CHECK (true); 