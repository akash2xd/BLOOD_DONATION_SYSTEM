/*
  # Fix Donation History and Rewards Policies

  1. Changes
    - Add proper RLS policies for donation_history table
    - Fix donor_rewards policies to allow trigger-based updates
    - Add policies for emergency request owners
*/

-- Enable RLS for donation_history if not already enabled
ALTER TABLE donation_history ENABLE ROW LEVEL SECURITY;

-- Drop existing policies if any
DROP POLICY IF EXISTS "Users can view their own donation history" ON donation_history;
DROP POLICY IF EXISTS "Users can insert donation history" ON donation_history;
DROP POLICY IF EXISTS "Emergency request owners can insert donation history" ON donation_history;
DROP POLICY IF EXISTS "System can manage donor rewards" ON donor_rewards;

-- Add policies for donation_history
CREATE POLICY "Users can view their own donation history"
  ON donation_history
  FOR SELECT
  TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM donors
      WHERE donors.id = donation_history.donor_id
      AND donors.user_id = auth.uid()
    )
  );

CREATE POLICY "Emergency request owners can insert donation history"
  ON donation_history
  FOR INSERT
  TO authenticated
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM emergency_requests
      WHERE emergency_requests.id = donation_history.request_id
      AND emergency_requests.user_id = auth.uid()
    )
  );

-- Drop existing policies for donor_rewards
DROP POLICY IF EXISTS "Users can update donor rewards" ON donor_rewards;
DROP POLICY IF EXISTS "Users can insert donor rewards" ON donor_rewards;
DROP POLICY IF EXISTS "Users can view their own rewards" ON donor_rewards;

-- Add updated policies for donor_rewards
CREATE POLICY "System can manage donor rewards"
  ON donor_rewards
  FOR ALL
  TO authenticated
  USING (true)
  WITH CHECK (true);

-- Grant necessary permissions
GRANT ALL ON TABLE donation_history TO authenticated;
GRANT ALL ON TABLE donor_rewards TO authenticated;

-- Add trigger to handle donor rewards separately from donation history
CREATE OR REPLACE FUNCTION handle_donation_rewards()
RETURNS TRIGGER AS $$
BEGIN
  -- Update or create donor rewards
  INSERT INTO donor_rewards (
    donor_id,
    points,
    lifetime_donations,
    current_tier,
    achievements
  )
  SELECT
    NEW.donor_id,
    COALESCE(points, 0) + NEW.points_earned,
    COALESCE(lifetime_donations, 0) + 1,
    CASE
      WHEN COALESCE(lifetime_donations, 0) + 1 >= 20 THEN 'platinum'
      WHEN COALESCE(lifetime_donations, 0) + 1 >= 10 THEN 'gold'
      WHEN COALESCE(lifetime_donations, 0) + 1 >= 5 THEN 'silver'
      ELSE 'bronze'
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
  WHERE donor_id = NEW.donor_id
  ON CONFLICT (donor_id) DO UPDATE
  SET
    points = donor_rewards.points + NEW.points_earned,
    lifetime_donations = donor_rewards.lifetime_donations + 1,
    current_tier = CASE
      WHEN donor_rewards.lifetime_donations + 1 >= 20 THEN 'platinum'
      WHEN donor_rewards.lifetime_donations + 1 >= 10 THEN 'gold'
      WHEN donor_rewards.lifetime_donations + 1 >= 5 THEN 'silver'
      ELSE 'bronze'
    END,
    achievements = CASE
      WHEN donor_rewards.lifetime_donations = 0 THEN
        jsonb_build_array(
          jsonb_build_object(
            'id', 'first_donation',
            'title', 'First Time Donor',
            'description', 'Completed your first blood donation',
            'date_earned', NOW()
          )
        )
      WHEN donor_rewards.lifetime_donations = 4 THEN
        donor_rewards.achievements || 
        jsonb_build_object(
          'id', 'regular_donor',
          'title', 'Regular Donor',
          'description', 'Completed 5 blood donations',
          'date_earned', NOW()
        )
      ELSE
        donor_rewards.achievements
    END,
    updated_at = NOW();

  -- Update donor's status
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

-- Drop existing trigger and create new one
DROP TRIGGER IF EXISTS handle_donation_rewards_trigger ON donation_history;
CREATE TRIGGER handle_donation_rewards_trigger
  AFTER INSERT ON donation_history
  FOR EACH ROW
  EXECUTE FUNCTION handle_donation_rewards(); 