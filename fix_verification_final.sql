-- FINAL FIX for verify_hospital_donation function
-- This fixes both:
-- 1. "column reference achievements is ambiguous" error
-- 2. "column is_read of relation notifications does not exist" error

-- First, drop the existing function
DO $$
DECLARE
    func_exists BOOLEAN;
BEGIN
    SELECT EXISTS (
        SELECT 1 FROM pg_proc p
        JOIN pg_namespace n ON p.pronamespace = n.oid
        WHERE n.nspname = 'public' AND p.proname = 'verify_hospital_donation'
    ) INTO func_exists;
    
    IF func_exists THEN
        EXECUTE 'DROP FUNCTION IF EXISTS public.verify_hospital_donation CASCADE';
        RAISE NOTICE 'Dropped existing verify_hospital_donation function';
    ELSE
        RAISE NOTICE 'No verify_hospital_donation function found to drop';
    END IF;
END $$;

-- Check if notifications table has is_read column
DO $$
DECLARE
    has_is_read BOOLEAN;
BEGIN
    SELECT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'notifications' 
        AND column_name = 'is_read'
    ) INTO has_is_read;
    
    IF NOT has_is_read THEN
        RAISE NOTICE 'Adding is_read column to notifications table';
        ALTER TABLE public.notifications ADD COLUMN is_read BOOLEAN DEFAULT FALSE;
    ELSE
        RAISE NOTICE 'is_read column already exists in notifications table';
    END IF;
END $$;

-- Create the fixed function
CREATE OR REPLACE FUNCTION public.verify_hospital_donation(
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
    v_lifetime_donations INTEGER := 0;
    v_points INTEGER := 0;
    v_current_achievements JSONB := '[]'::jsonb;
    v_new_achievement JSONB := NULL;
    v_achievement_earned BOOLEAN := FALSE;
    v_has_is_read BOOLEAN;
BEGIN
    -- Update the donation record with explicit table alias to prevent column ambiguity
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
    
    -- Return false if no donation found
    IF v_donor_id IS NULL THEN
        RETURN FALSE;
    END IF;
    
    -- Check if notifications table has is_read column
    SELECT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'notifications' 
        AND column_name = 'is_read'
    ) INTO v_has_is_read;
    
    -- Only process rewards and notifications if the donation is completed
    IF p_status = 'completed' THEN
        -- Get donor user ID
        SELECT d.user_id INTO v_donor_user_id
        FROM public.donors AS d
        WHERE d.id = v_donor_id;
        
        -- Update donor profile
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
        
        -- Get current reward data
        SELECT 
            COALESCE(lifetime_donations, 0),
            COALESCE(points, 0),
            COALESCE(achievements, '[]'::jsonb)
        INTO 
            v_lifetime_donations,
            v_points,
            v_current_achievements
        FROM public.donor_rewards
        WHERE donor_id = v_donor_id;
        
        -- Increment values
        v_lifetime_donations := COALESCE(v_lifetime_donations, 0) + 1;
        v_points := COALESCE(v_points, 0) + 100;
        
        -- Create achievement based on donation count
        CASE v_lifetime_donations
            WHEN 1 THEN
                v_new_achievement := jsonb_build_object(
                    'id', 'first_donation',
                    'name', 'First Blood',
                    'description', 'Completed your first blood donation',
                    'icon', 'droplet',
                    'earned_at', NOW()
                );
                v_achievement_earned := TRUE;
            WHEN 5 THEN
                v_new_achievement := jsonb_build_object(
                    'id', 'five_donations',
                    'name', 'Regular Donor',
                    'description', 'Completed 5 blood donations',
                    'icon', 'heart',
                    'earned_at', NOW()
                );
                v_achievement_earned := TRUE;
            WHEN 10 THEN
                v_new_achievement := jsonb_build_object(
                    'id', 'ten_donations',
                    'name', 'Blood Champion',
                    'description', 'Completed 10 blood donations',
                    'icon', 'award',
                    'earned_at', NOW()
                );
                v_achievement_earned := TRUE;
            WHEN 20 THEN
                v_new_achievement := jsonb_build_object(
                    'id', 'twenty_donations',
                    'name', 'Lifesaver Elite',
                    'description', 'Completed 20 blood donations',
                    'icon', 'star',
                    'earned_at', NOW()
                );
                v_achievement_earned := TRUE;
            ELSE
                v_new_achievement := NULL;
                v_achievement_earned := FALSE;
        END CASE;
        
        -- Update donor_rewards - no conflicts with table column names since using all local variables
        IF EXISTS (SELECT 1 FROM public.donor_rewards WHERE donor_id = v_donor_id) THEN
            UPDATE public.donor_rewards
            SET 
                lifetime_donations = v_lifetime_donations,
                points = v_points,
                achievements = CASE 
                    WHEN v_achievement_earned THEN 
                        v_current_achievements || v_new_achievement
                    ELSE 
                        v_current_achievements
                END,
                updated_at = NOW()
            WHERE donor_id = v_donor_id;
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
                v_points,
                CASE WHEN v_achievement_earned THEN 
                    jsonb_build_array(v_new_achievement) 
                ELSE 
                    '[]'::jsonb 
                END,
                NOW(),
                NOW()
            );
        END IF;
        
        -- Create verification notification
        IF v_donor_user_id IS NOT NULL THEN
            -- Add achievement notification if earned
            IF v_achievement_earned THEN
                -- Insert notification with conditional is_read column
                IF v_has_is_read THEN
                    INSERT INTO public.notifications (
                        user_id,
                        title,
                        message,
                        type,
                        is_read,
                        data,
                        created_at
                    ) VALUES (
                        v_donor_user_id,
                        'Achievement Unlocked!',
                        'You earned a new achievement for your blood donation',
                        'achievement',
                        FALSE,
                        jsonb_build_object(
                            'achievement_id', (v_new_achievement->>'id'),
                            'achievement_name', (v_new_achievement->>'name'),
                            'donation_id', p_donation_id
                        ),
                        NOW()
                    );
                ELSE
                    INSERT INTO public.notifications (
                        user_id,
                        title,
                        message,
                        type,
                        data,
                        created_at
                    ) VALUES (
                        v_donor_user_id,
                        'Achievement Unlocked!',
                        'You earned a new achievement for your blood donation',
                        'achievement',
                        jsonb_build_object(
                            'achievement_id', (v_new_achievement->>'id'),
                            'achievement_name', (v_new_achievement->>'name'),
                            'donation_id', p_donation_id
                        ),
                        NOW()
                    );
                END IF;
            END IF;
            
            -- Add donation verification notification
            IF v_has_is_read THEN
                INSERT INTO public.notifications (
                    user_id,
                    title,
                    message,
                    type,
                    is_read,
                    data,
                    created_at
                ) VALUES (
                    v_donor_user_id,
                    'Donation Verified',
                    'Your blood donation has been verified by the hospital',
                    'donation_verified',
                    FALSE,
                    jsonb_build_object(
                        'donation_id', p_donation_id,
                        'verified_at', NOW(),
                        'units', p_units_donated
                    ),
                    NOW()
                );
            ELSE
                INSERT INTO public.notifications (
                    user_id,
                    title,
                    message,
                    type,
                    data,
                    created_at
                ) VALUES (
                    v_donor_user_id,
                    'Donation Verified',
                    'Your blood donation has been verified by the hospital',
                    'donation_verified',
                    jsonb_build_object(
                        'donation_id', p_donation_id,
                        'verified_at', NOW(),
                        'units', p_units_donated
                    ),
                    NOW()
                );
            END IF;
        END IF;
    END IF;
    
    RETURN TRUE;
END;
$$;

-- Grant execute permissions
GRANT EXECUTE ON FUNCTION public.verify_hospital_donation TO authenticated;

-- Verify function was created
DO $$
BEGIN
    RAISE NOTICE 'Successfully updated verify_hospital_donation function';
END $$; 