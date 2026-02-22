-- Direct fix for the verify_hospital_donation function 
-- This addresses the "column reference achievements is ambiguous" error
-- AND ensures parameter order matches what the frontend component expects

-- Drop the existing function
DROP FUNCTION IF EXISTS verify_hospital_donation;

-- Create a simplified version of the function that avoids the ambiguity issue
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
BEGIN
    -- Update the donation record with explicit table alias
    UPDATE public.hospital_donations as hd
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
    
    -- If donation is completed, update donor information
    IF p_status = 'completed' AND v_donor_id IS NOT NULL THEN
        -- Get donor user ID for notifications
        DECLARE
            v_donor_user_id UUID;
        BEGIN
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
            
            -- Update donor rewards - Simple version to avoid the ambiguity issue
            -- First get the current values
            DECLARE
                v_lifetime_donations INTEGER := 0;
                v_total_points INTEGER := 0;
                v_current_achievements JSONB := '[]'::jsonb;
                v_new_achievements JSONB := '[]'::jsonb;
                v_achievement_earned BOOLEAN := FALSE;
            BEGIN
                -- Get current values
                SELECT 
                    COALESCE(dr.lifetime_donations, 0),
                    COALESCE(dr.points, 0),
                    COALESCE(dr.achievements, '[]'::jsonb)
                INTO 
                    v_lifetime_donations,
                    v_total_points,
                    v_current_achievements
                FROM public.donor_rewards dr
                WHERE dr.donor_id = v_donor_id;
                
                -- Increment counters
                v_lifetime_donations := v_lifetime_donations + 1;
                v_total_points := v_total_points + 100;
                
                -- Add appropriate achievement based on number of donations
                IF v_lifetime_donations = 1 THEN
                    v_new_achievements := jsonb_build_object(
                        'id', 'first_donation',
                        'name', 'First Blood',
                        'description', 'Completed your first blood donation',
                        'icon', 'droplet',
                        'earned_at', NOW()
                    );
                    v_achievement_earned := TRUE;
                ELSIF v_lifetime_donations = 5 THEN
                    v_new_achievements := jsonb_build_object(
                        'id', 'five_donations',
                        'name', 'Regular Donor',
                        'description', 'Completed 5 blood donations',
                        'icon', 'heart',
                        'earned_at', NOW()
                    );
                    v_achievement_earned := TRUE;
                ELSIF v_lifetime_donations = 10 THEN
                    v_new_achievements := jsonb_build_object(
                        'id', 'ten_donations',
                        'name', 'Blood Champion',
                        'description', 'Completed 10 blood donations',
                        'icon', 'award',
                        'earned_at', NOW()
                    );
                    v_achievement_earned := TRUE;
                ELSIF v_lifetime_donations = 20 THEN
                    v_new_achievements := jsonb_build_object(
                        'id', 'twenty_donations',
                        'name', 'Lifesaver Elite',
                        'description', 'Completed 20 blood donations',
                        'icon', 'star',
                        'earned_at', NOW()
                    );
                    v_achievement_earned := TRUE;
                END IF;
                
                -- Update or insert donor rewards with explicit column references
                IF EXISTS (SELECT 1 FROM public.donor_rewards WHERE donor_id = v_donor_id) THEN
                    UPDATE public.donor_rewards AS rewards
                    SET 
                        lifetime_donations = v_lifetime_donations,
                        points = v_total_points,
                        achievements = CASE
                            WHEN v_achievement_earned THEN v_current_achievements || v_new_achievements
                            ELSE v_current_achievements
                        END,
                        updated_at = NOW()
                    WHERE rewards.donor_id = v_donor_id;
                ELSE
                    INSERT INTO public.donor_rewards (
                        donor_id,
                        lifetime_donations,
                        points,
                        achievements,
                        created_at,
                        updated_at
                    ) VALUES (
                        v_donor_id,
                        v_lifetime_donations,
                        v_total_points,
                        CASE WHEN v_achievement_earned THEN v_new_achievements ELSE '[]'::jsonb END,
                        NOW(),
                        NOW()
                    );
                END IF;
                
                -- Add achievement notification if earned
                IF v_achievement_earned AND v_donor_user_id IS NOT NULL THEN
                    INSERT INTO public.notifications (
                        user_id,
                        title,
                        message,
                        type,
                        created_at,
                        data
                    ) VALUES (
                        v_donor_user_id,
                        'Achievement Unlocked!',
                        'You earned a new achievement for your blood donation',
                        'achievement',
                        NOW(),
                        jsonb_build_object(
                            'achievement_id', (v_new_achievements->>'id'),
                            'achievement_name', (v_new_achievements->>'name'),
                            'donation_id', p_donation_id
                        )
                    );
                END IF;
                
                -- Add verification notification
                IF v_donor_user_id IS NOT NULL THEN
                    INSERT INTO public.notifications (
                        user_id,
                        title,
                        message,
                        type,
                        created_at,
                        data
                    ) VALUES (
                        v_donor_user_id,
                        'Donation Verified',
                        'Your blood donation has been verified by the hospital',
                        'donation_verified',
                        NOW(),
                        jsonb_build_object(
                            'donation_id', p_donation_id,
                            'verified_at', NOW(),
                            'units', p_units_donated
                        )
                    );
                END IF;
            END;
        END;
    END IF;
    
    RETURN FOUND;
END;
$$;

-- Grant execute permissions
GRANT EXECUTE ON FUNCTION verify_hospital_donation TO authenticated;

-- Add detailed SQL comment to help future devs understand what this fixes
COMMENT ON FUNCTION verify_hospital_donation IS 
'This function verifies a hospital donation and updates donor rewards.
It was modified to fix the "column reference achievements is ambiguous" error
by using explicit table aliases and local variables.
Parameter order matches what the frontend expects.';

-- Report success
DO $$
BEGIN
    RAISE NOTICE 'verify_hospital_donation function has been updated';
END $$; 