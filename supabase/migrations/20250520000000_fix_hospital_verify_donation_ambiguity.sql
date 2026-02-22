-- Migration to fix the "column reference achievements is ambiguous" error in verify_hospital_donation function

-- First, drop the existing function
DROP FUNCTION IF EXISTS verify_hospital_donation;

-- Create an improved version with explicit table aliases to avoid column ambiguity
CREATE OR REPLACE FUNCTION verify_hospital_donation(
    p_donation_id UUID,
    p_status TEXT,
    p_verified_by UUID,
    p_blood_group_after_test TEXT DEFAULT NULL,
    p_notes TEXT DEFAULT NULL,
    p_units_donated INTEGER DEFAULT 1
)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
    v_donor_id UUID;
    v_donation_date TIMESTAMP WITH TIME ZONE;
    v_donor_user_id UUID;
    v_lifetime_donations INTEGER;
    v_total_points INTEGER;
    v_achievements JSONB;
    v_achievement_earned BOOLEAN := FALSE;
BEGIN
    -- Update the donation record with explicit table alias
    UPDATE public.hospital_donations AS hd
    SET 
        status = p_status,
        verified_by = p_verified_by,
        verified_at = NOW(),
        blood_group_after_test = COALESCE(p_blood_group_after_test, hd.blood_group_after_test),
        notes = CASE WHEN p_notes IS NOT NULL THEN 
                    COALESCE(hd.notes, '') || E'\n' || p_notes
                ELSE 
                    hd.notes 
                END,
        units_donated = COALESCE(p_units_donated, hd.units_donated, 1),
        updated_at = NOW()
    WHERE hd.id = p_donation_id
    RETURNING hd.donor_id, hd.donation_date INTO v_donor_id, v_donation_date;
    
    -- If no donation found or not completed, return false
    IF v_donor_id IS NULL THEN
        RETURN FALSE;
    END IF;
    
    -- If donation is completed, update donor information and rewards
    IF p_status = 'completed' THEN
        -- Get donor's user_id for notifications
        SELECT d.user_id INTO v_donor_user_id
        FROM public.donors d
        WHERE d.id = v_donor_id;
        
        -- Update donor profile with latest donation
        UPDATE public.donors AS d
        SET 
            last_donation_date = v_donation_date,
            is_available = FALSE,
            status = 'cooldown',
            next_eligible_date = v_donation_date + INTERVAL '90 days',
            donation_points = COALESCE(d.donation_points, 0) + 100,
            reward_points = COALESCE(d.reward_points, 0) + 100,
            total_donations = COALESCE(d.total_donations, 0) + 1,
            updated_at = NOW()
        WHERE d.id = v_donor_id;
        
        -- Get current donor rewards data
        SELECT 
            dr.lifetime_donations, 
            dr.points,
            COALESCE(dr.achievements, '[]'::jsonb)
        INTO 
            v_lifetime_donations, 
            v_total_points,
            v_achievements
        FROM public.donor_rewards dr
        WHERE dr.donor_id = v_donor_id;
        
        -- Initialize if no rewards record exists
        IF v_lifetime_donations IS NULL THEN
            v_lifetime_donations := 0;
            v_total_points := 0;
            v_achievements := '[]'::jsonb;
        END IF;
        
        -- Increment values
        v_lifetime_donations := v_lifetime_donations + 1;
        v_total_points := v_total_points + 100;
        
        -- Add achievements based on total donations with explicit achievement structure
        IF v_lifetime_donations = 1 THEN
            v_achievements := v_achievements || jsonb_build_object(
                'id', 'first_donation',
                'name', 'First Blood',
                'description', 'Completed your first blood donation',
                'icon', 'droplet',
                'earned_at', NOW()
            );
            v_achievement_earned := TRUE;
        ELSIF v_lifetime_donations = 5 THEN
            v_achievements := v_achievements || jsonb_build_object(
                'id', 'five_donations',
                'name', 'Regular Donor',
                'description', 'Completed 5 blood donations',
                'icon', 'heart',
                'earned_at', NOW()
            );
            v_achievement_earned := TRUE;
        ELSIF v_lifetime_donations = 10 THEN
            v_achievements := v_achievements || jsonb_build_object(
                'id', 'ten_donations',
                'name', 'Blood Champion',
                'description', 'Completed 10 blood donations',
                'icon', 'award',
                'earned_at', NOW()
            );
            v_achievement_earned := TRUE;
        ELSIF v_lifetime_donations = 20 THEN
            v_achievements := v_achievements || jsonb_build_object(
                'id', 'twenty_donations',
                'name', 'Lifesaver Elite',
                'description', 'Completed 20 blood donations',
                'icon', 'star',
                'earned_at', NOW()
            );
            v_achievement_earned := TRUE;
        END IF;
        
        -- Update donor rewards with careful explicit column references
        INSERT INTO public.donor_rewards AS dr (
            donor_id,
            lifetime_donations,
            points,
            achievements,
            created_at,
            updated_at
        )
        VALUES (
            v_donor_id,
            v_lifetime_donations,
            v_total_points,
            v_achievements,
            NOW(),
            NOW()
        )
        ON CONFLICT (donor_id)
        DO UPDATE SET
            lifetime_donations = EXCLUDED.lifetime_donations,
            points = EXCLUDED.points,
            achievements = CASE 
                WHEN v_achievement_earned THEN EXCLUDED.achievements
                ELSE dr.achievements
            END,
            updated_at = NOW();
        
        -- Create notification if achievement earned
        IF v_achievement_earned AND v_donor_user_id IS NOT NULL THEN
            INSERT INTO public.notifications (
                user_id,
                title,
                message,
                type,
                is_read,
                data,
                created_at
            )
            VALUES (
                v_donor_user_id,
                'Achievement Unlocked!',
                'You earned a new achievement for your blood donation',
                'achievement',
                FALSE,
                jsonb_build_object(
                    'donation_id', p_donation_id,
                    'lifetime_donations', v_lifetime_donations,
                    'achievement_id', CASE
                        WHEN v_lifetime_donations = 1 THEN 'first_donation'
                        WHEN v_lifetime_donations = 5 THEN 'five_donations'
                        WHEN v_lifetime_donations = 10 THEN 'ten_donations'
                        WHEN v_lifetime_donations = 20 THEN 'twenty_donations'
                        ELSE NULL
                    END
                ),
                NOW()
            );
        END IF;
        
        -- Create notification for donation verification
        IF v_donor_user_id IS NOT NULL THEN
            INSERT INTO public.notifications (
                user_id,
                title,
                message,
                type,
                is_read,
                data,
                created_at
            )
            VALUES (
                v_donor_user_id,
                'Donation Verified',
                'Your blood donation has been verified by the hospital',
                'donation_verified',
                FALSE,
                jsonb_build_object(
                    'donation_id', p_donation_id,
                    'verified_at', NOW(),
                    'units_donated', p_units_donated
                ),
                NOW()
            );
        END IF;
    END IF;
    
    RETURN TRUE;
END;
$$;

-- Grant execute permissions
GRANT EXECUTE ON FUNCTION verify_hospital_donation TO authenticated;

-- Notify of completion
DO $$
BEGIN
    RAISE NOTICE 'verify_hospital_donation function updated to fix column ambiguity';
END $$; 