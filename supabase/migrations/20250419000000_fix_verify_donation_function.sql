-- Migration to fix the verify_hospital_donation function
-- The error occurs because the column d.donation_count does not exist in the donors table
-- It should be using donation_points instead

-- Drop the existing function
DROP FUNCTION IF EXISTS verify_hospital_donation;

-- Check which columns exist in the donors table
DO $$
DECLARE
    has_reward_points BOOLEAN;
BEGIN
    -- Check if reward_points column exists
    SELECT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'donors' 
        AND column_name = 'reward_points'
    ) INTO has_reward_points;
    
    RAISE NOTICE 'has_reward_points: %', has_reward_points;
END $$;

-- Create the appropriate function based on column existence
-- First version - uses both donation_points and reward_points
CREATE OR REPLACE FUNCTION verify_hospital_donation(
    p_donation_id UUID,
    p_verified_by UUID,
    p_status TEXT DEFAULT 'completed',
    p_blood_group_after_test TEXT DEFAULT NULL,
    p_notes TEXT DEFAULT NULL
)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
    v_donor_id UUID;
    v_donation_date TIMESTAMP WITH TIME ZONE;
    has_reward_points BOOLEAN;
BEGIN
    -- Check if reward_points column exists
    SELECT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'donors' 
        AND column_name = 'reward_points'
    ) INTO has_reward_points;

    -- Update the donation record
    UPDATE public.hospital_donations
    SET 
        status = p_status,
        verified_by = p_verified_by,
        verified_at = NOW(),
        blood_group_after_test = COALESCE(p_blood_group_after_test, blood_group_after_test),
        notes = CASE WHEN p_notes IS NOT NULL THEN 
                    COALESCE(notes, '') || E'\n' || p_notes
                ELSE 
                    notes 
                END,
        updated_at = NOW()
    WHERE id = p_donation_id
    RETURNING donor_id, donation_date INTO v_donor_id, v_donation_date;
    
    -- If donation is completed, update donor information
    IF p_status = 'completed' AND v_donor_id IS NOT NULL THEN
        IF has_reward_points THEN
            -- Update donor profile with latest donation - using reward_points
            UPDATE public.donors
            SET 
                last_donation_date = v_donation_date,
                is_available = FALSE,
                status = 'cooldown',
                next_eligible_date = v_donation_date + INTERVAL '90 days',
                reward_points = COALESCE(reward_points, 0) + 100,
                total_donations = COALESCE(total_donations, 0) + 1,
                updated_at = NOW()
            WHERE id = v_donor_id;
        ELSE
            -- Update donor profile with latest donation - using donation_points
            UPDATE public.donors
            SET 
                last_donation_date = v_donation_date,
                is_available = FALSE,
                status = 'cooldown',
                next_eligible_date = v_donation_date + INTERVAL '90 days',
                donation_points = COALESCE(donation_points, 0) + 100,
                total_donations = COALESCE(total_donations, 0) + 1,
                updated_at = NOW()
            WHERE id = v_donor_id;
        END IF;
        
        -- Update donor rewards
        INSERT INTO public.donor_rewards (
            donor_id, 
            points, 
            lifetime_donations
        )
        VALUES (
            v_donor_id, 
            100, 
            1
        )
        ON CONFLICT (donor_id) 
        DO UPDATE SET
            points = donor_rewards.points + 100,
            lifetime_donations = donor_rewards.lifetime_donations + 1,
            updated_at = NOW();
    END IF;
    
    RETURN FOUND;
END;
$$;

-- Grant execute permissions
GRANT EXECUTE ON FUNCTION verify_hospital_donation TO authenticated;

-- Add both columns if needed to ensure future compatibility
DO $$
BEGIN
    -- Add donation_points column if it doesn't exist
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'donors' 
        AND column_name = 'donation_points'
    ) THEN
        ALTER TABLE public.donors ADD COLUMN donation_points INTEGER DEFAULT 0;
    END IF;
    
    -- Add reward_points column if it doesn't exist
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'donors' 
        AND column_name = 'reward_points'
    ) THEN
        ALTER TABLE public.donors ADD COLUMN reward_points INTEGER DEFAULT 0;
    END IF;
    
    -- Sync both point columns if they both exist
    IF EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'donors' 
        AND column_name = 'donation_points'
    ) AND EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'donors' 
        AND column_name = 'reward_points'
    ) THEN
        UPDATE public.donors
        SET reward_points = donation_points
        WHERE reward_points IS NULL OR reward_points != donation_points;
    END IF;
    
    -- Add total_donations column if it doesn't exist
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'donors' 
        AND column_name = 'total_donations'
    ) THEN
        ALTER TABLE public.donors ADD COLUMN total_donations INTEGER DEFAULT 0;
    END IF;
END $$; 