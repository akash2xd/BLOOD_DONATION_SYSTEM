-- Add missing columns to donors table if they don't exist
DO $$ 
BEGIN
    IF NOT EXISTS (SELECT 1 FROM information_schema.columns 
                  WHERE table_name = 'donors' AND column_name = 'total_donations') THEN
        ALTER TABLE donors ADD COLUMN total_donations INTEGER DEFAULT 0;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM information_schema.columns 
                  WHERE table_name = 'donors' AND column_name = 'next_eligible_date') THEN
        ALTER TABLE donors ADD COLUMN next_eligible_date TIMESTAMPTZ;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM information_schema.columns 
                  WHERE table_name = 'donors' AND column_name = 'donation_points') THEN
        ALTER TABLE donors ADD COLUMN donation_points INTEGER DEFAULT 0;
    END IF;
END $$;

-- Create function to calculate total donations
CREATE OR REPLACE FUNCTION calculate_donor_total_donations(donor_id UUID)
RETURNS INTEGER AS $$
DECLARE
    total INTEGER;
BEGIN
    SELECT COALESCE(SUM(units_donated), 0)
    INTO total
    FROM blood_donations
    WHERE donor_id = $1 AND verification_status = 'verified';
    RETURN total;
END;
$$ LANGUAGE plpgsql;

-- Create function to update donor status after donation
CREATE OR REPLACE FUNCTION update_donor_status()
RETURNS TRIGGER AS $$
DECLARE
    v_total_donations INTEGER;
    v_total_points INTEGER;
    v_achievements JSONB;
BEGIN
    -- Only proceed if the donation is verified
    IF NEW.verification_status = 'verified' THEN
        -- Calculate total donations
        SELECT COALESCE(SUM(units_donated), 0)
        INTO v_total_donations
        FROM blood_donations
        WHERE donor_id = NEW.donor_id AND verification_status = 'verified';

        -- Update donor's total donations and status
        UPDATE donors
        SET 
            total_donations = v_total_donations,
            last_donation_date = NEW.donation_date,
            next_eligible_date = NEW.donation_date + INTERVAL '90 days',
            is_available = false,
            status = 'inactive',
            updated_at = NOW()
        WHERE id = NEW.donor_id;

        -- Get current rewards data
        SELECT 
            COALESCE(points, 0),
            COALESCE(achievements, '[]'::jsonb)
        INTO 
            v_total_points,
            v_achievements
        FROM donor_rewards
        WHERE donor_id = NEW.donor_id;

        -- Set default values if no existing rewards
        IF v_total_points IS NULL THEN
            v_total_points := 0;
            v_achievements := '[]'::jsonb;
        END IF;

        -- Update donor rewards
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

-- Drop existing trigger if exists
DROP TRIGGER IF EXISTS update_donor_status_trigger ON blood_donations;

-- Create trigger for blood donations
CREATE TRIGGER update_donor_status_trigger
    AFTER INSERT OR UPDATE OF verification_status
    ON blood_donations
    FOR EACH ROW
    EXECUTE FUNCTION update_donor_status();

-- Create function to automatically update donor availability
CREATE OR REPLACE FUNCTION update_donor_availability()
RETURNS void AS $$
BEGIN
    -- Use security definer to bypass RLS
    SET LOCAL ROLE postgres;
    
    UPDATE donors
    SET 
        is_available = CASE 
            WHEN next_eligible_date IS NULL OR next_eligible_date <= NOW() THEN true
            ELSE false
        END,
        status = CASE 
            WHEN next_eligible_date IS NULL OR next_eligible_date <= NOW() THEN 'active'
            ELSE 'inactive'
        END
    WHERE next_eligible_date IS NOT NULL;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Grant execute permission to authenticated users
GRANT EXECUTE ON FUNCTION update_donor_availability() TO authenticated; 