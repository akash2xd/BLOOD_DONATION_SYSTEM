-- Migration to ensure donors table has necessary reward tracking columns

-- Make sure donors table has the required columns for reward tracking
DO $$
BEGIN
    -- Check for donation_points column
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'donors' 
        AND column_name = 'donation_points'
    ) THEN
        -- Add donation_points column
        ALTER TABLE public.donors 
        ADD COLUMN donation_points INTEGER DEFAULT 0;
    END IF;

    -- Check for reward_points column
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'donors' 
        AND column_name = 'reward_points'
    ) THEN
        -- Add reward_points column
        ALTER TABLE public.donors 
        ADD COLUMN reward_points INTEGER DEFAULT 0;
    END IF;

    -- Check for total_donations column
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'donors' 
        AND column_name = 'total_donations'
    ) THEN
        -- Add total_donations column
        ALTER TABLE public.donors 
        ADD COLUMN total_donations INTEGER DEFAULT 0;
    END IF;

    -- If both donation_points and reward_points exist, sync their values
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
        -- Make sure reward_points matches donation_points
        UPDATE public.donors
        SET reward_points = donation_points
        WHERE reward_points != donation_points;
    END IF;
END $$;

-- Fix the verify_hospital_donation function to work with the correct columns
DROP FUNCTION IF EXISTS verify_hospital_donation;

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
BEGIN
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
        -- Update donor profile with latest donation
        UPDATE public.donors
        SET 
            last_donation_date = v_donation_date,
            is_available = FALSE,
            status = 'cooldown',
            next_eligible_date = v_donation_date + INTERVAL '90 days',
            reward_points = COALESCE(reward_points, 0) + 100,
            donation_points = COALESCE(donation_points, 0) + 100,
            total_donations = COALESCE(total_donations, 0) + 1,
            updated_at = NOW()
        WHERE id = v_donor_id;
        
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