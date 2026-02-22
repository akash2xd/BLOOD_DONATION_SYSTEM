-- Drop existing policies if they exist
DROP POLICY IF EXISTS "Users can view their own rewards" ON donor_rewards;
DROP POLICY IF EXISTS "Users can update their own rewards" ON donor_rewards;

-- Create updated policies with explicit table references
CREATE POLICY "Users can view their own rewards"
  ON donor_rewards
  FOR SELECT
  TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM donors d
      WHERE d.id = donor_rewards.donor_id
      AND d.user_id = auth.uid()
    )
  );

CREATE POLICY "Users can update their own rewards"
  ON donor_rewards
  FOR UPDATE
  TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM donors d
      WHERE d.id = donor_rewards.donor_id
      AND d.user_id = auth.uid()
    )
  );

-- Update the update_donor_status function to use explicit table references
CREATE OR REPLACE FUNCTION update_donor_status()
RETURNS TRIGGER AS $$
DECLARE
    v_total_donations INTEGER;
    v_total_points INTEGER;
    v_achievements JSONB;
BEGIN
    -- Only proceed if the donation is verified
    IF NEW.verification_status = 'verified' THEN
        -- Calculate total donations with explicit table reference
        SELECT COALESCE(SUM(bd.units_donated), 0)
        INTO v_total_donations
        FROM blood_donations bd
        WHERE bd.donor_id = NEW.donor_id 
        AND bd.verification_status = 'verified';

        -- Update donor's total donations and status
        UPDATE donors d
        SET 
            total_donations = v_total_donations,
            last_donation_date = NEW.donation_date,
            next_eligible_date = NEW.donation_date + INTERVAL '90 days',
            is_available = false,
            status = 'inactive',
            updated_at = NOW()
        WHERE d.id = NEW.donor_id;

        -- Get current rewards data with explicit table reference
        SELECT 
            COALESCE(dr.points, 0),
            COALESCE(dr.achievements, '[]'::jsonb)
        INTO 
            v_total_points,
            v_achievements
        FROM donor_rewards dr
        WHERE dr.donor_id = NEW.donor_id;

        -- Set default values if no existing rewards
        IF v_total_points IS NULL THEN
            v_total_points := 0;
            v_achievements := '[]'::jsonb;
        END IF;

        -- Update donor rewards with explicit table reference
        INSERT INTO donor_rewards (
            donor_id,
            points,
            lifetime_donations,
            current_tier,
            achievements,
            updated_at
        )
        VALUES (
            NEW.donor_id,
            v_total_points + (NEW.units_donated * 100),
            v_total_donations,
            CASE
                WHEN v_total_donations >= 20 THEN 'platinum'
                WHEN v_total_donations >= 10 THEN 'gold'
                WHEN v_total_donations >= 5 THEN 'silver'
                ELSE 'bronze'
            END,
            CASE
                WHEN v_total_donations = 1 THEN
                    jsonb_build_array(
                        jsonb_build_object(
                            'id', 'first_donation',
                            'title', 'First Time Donor',
                            'description', 'Completed your first blood donation',
                            'date_earned', NOW(),
                            'icon', 'award'
                        )
                    )
                WHEN v_total_donations = 5 THEN
                    v_achievements || 
                    jsonb_build_object(
                        'id', 'regular_donor',
                        'title', 'Regular Donor',
                        'description', 'Completed 5 blood donations',
                        'date_earned', NOW(),
                        'icon', 'shield'
                    )
                WHEN v_total_donations = 10 THEN
                    v_achievements || 
                    jsonb_build_object(
                        'id', 'gold_donor',
                        'title', 'Gold Donor',
                        'description', 'Completed 10 blood donations',
                        'date_earned', NOW(),
                        'icon', 'trophy'
                    )
                WHEN v_total_donations = 20 THEN
                    v_achievements || 
                    jsonb_build_object(
                        'id', 'platinum_donor',
                        'title', 'Platinum Donor',
                        'description', 'Completed 20 blood donations',
                        'date_earned', NOW(),
                        'icon', 'star'
                    )
                ELSE
                    v_achievements
            END,
            NOW()
        )
        ON CONFLICT (donor_id) 
        DO UPDATE SET
            points = EXCLUDED.points,
            lifetime_donations = EXCLUDED.lifetime_donations,
            current_tier = EXCLUDED.current_tier,
            achievements = 
                CASE
                    WHEN v_total_donations IN (1, 5, 10, 20) 
                    THEN EXCLUDED.achievements
                    ELSE donor_rewards.achievements
                END,
            updated_at = EXCLUDED.updated_at;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql; 