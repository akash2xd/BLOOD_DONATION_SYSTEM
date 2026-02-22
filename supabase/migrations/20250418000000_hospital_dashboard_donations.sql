-- Migration to add verification fields to hospital_donations for the Hospital Dashboard

-- Add verification-related columns to hospital_donations if they don't exist
DO $$
BEGIN
    -- Add verified_by column to track which hospital staff verified the donation
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'hospital_donations' 
        AND column_name = 'verified_by'
    ) THEN
        ALTER TABLE public.hospital_donations 
        ADD COLUMN verified_by UUID REFERENCES auth.users(id);
    END IF;

    -- Add verified_at column to track when the donation was verified
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'hospital_donations' 
        AND column_name = 'verified_at'
    ) THEN
        ALTER TABLE public.hospital_donations 
        ADD COLUMN verified_at TIMESTAMP WITH TIME ZONE;
    END IF;

    -- Add donor_name column to easily display donor name
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'hospital_donations' 
        AND column_name = 'donor_name'
    ) THEN
        ALTER TABLE public.hospital_donations 
        ADD COLUMN donor_name TEXT;
    END IF;

    -- Add slot_time column if it doesn't exist (for displaying time separately)
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'hospital_donations' 
        AND column_name = 'slot_time'
    ) THEN
        -- First add the column
        ALTER TABLE public.hospital_donations 
        ADD COLUMN slot_time TIME;
        
        -- Then populate it from donation_date for existing records
        UPDATE public.hospital_donations
        SET slot_time = donation_date::time
        WHERE slot_time IS NULL AND donation_date IS NOT NULL;
    END IF;

    -- Ensure status column has appropriate check constraint 
    -- First drop existing constraint if any
    ALTER TABLE public.hospital_donations 
    DROP CONSTRAINT IF EXISTS hospital_donations_status_check;

    -- Add new constraint with more status options
    ALTER TABLE public.hospital_donations 
    ADD CONSTRAINT hospital_donations_status_check
    CHECK (status IN ('scheduled', 'confirmed', 'completed', 'cancelled', 'no_show', 'rejected'));
END $$;

-- Create a function to verify a donation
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
            donation_count = COALESCE(donation_count, 0) + 1,
            reward_points = COALESCE(reward_points, 0) + 100,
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

-- Create a new RPC function to fetch scheduled donations for a hospital
CREATE OR REPLACE FUNCTION get_hospital_scheduled_donations(
    p_hospital_id UUID
)
RETURNS TABLE (
    id UUID,
    donor_id UUID,
    donor_name TEXT,
    blood_type TEXT,
    donation_date TIMESTAMP WITH TIME ZONE,
    slot_time TIME,
    status TEXT,
    notes TEXT,
    slot_id UUID,
    verified_by UUID,
    verified_at TIMESTAMP WITH TIME ZONE,
    blood_group_before_test TEXT,
    blood_group_after_test TEXT
)
LANGUAGE sql
SECURITY DEFINER
AS $$
    SELECT 
        hd.id,
        hd.donor_id,
        COALESCE(hd.donor_name, CONCAT(d.first_name, ' ', d.last_name)) as donor_name,
        d.blood_type,
        hd.donation_date,
        hd.slot_time,
        hd.status,
        hd.notes,
        hd.slot_id,
        hd.verified_by,
        hd.verified_at,
        hd.blood_group_before_test,
        hd.blood_group_after_test
    FROM 
        public.hospital_donations hd
    JOIN 
        public.donors d ON hd.donor_id = d.id
    WHERE 
        hd.hospital_id = p_hospital_id
    ORDER BY 
        hd.donation_date DESC, hd.slot_time ASC;
$$;

-- Grant execute permissions
GRANT EXECUTE ON FUNCTION verify_hospital_donation TO authenticated;
GRANT EXECUTE ON FUNCTION get_hospital_scheduled_donations TO authenticated; 