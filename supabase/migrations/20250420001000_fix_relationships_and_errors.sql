-- This migration fixes potential foreign key relationship issues and resolves any type inconsistencies
-- across the various tables used for donations, slots, and user information.

-- 1. Ensure the donors table has consistent references to auth.users
DO $$
BEGIN
    -- Check if 'user_id' column exists
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'public'
        AND table_name = 'donors'
        AND column_name = 'user_id'
    ) THEN
        ALTER TABLE public.donors
        ADD COLUMN user_id UUID REFERENCES auth.users(id) ON DELETE CASCADE;
        
        RAISE NOTICE 'Added user_id column to donors table';
    END IF;

    -- Update any foreign key constraint to ensure proper relationships
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conname = 'donors_user_id_fkey'
    ) THEN
        BEGIN
            ALTER TABLE public.donors DROP CONSTRAINT IF EXISTS donors_user_id_fkey;
            
            ALTER TABLE public.donors
            ADD CONSTRAINT donors_user_id_fkey
            FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
            
            RAISE NOTICE 'Added foreign key constraint between donors and auth.users';
        EXCEPTION WHEN OTHERS THEN
            RAISE NOTICE 'Could not add foreign key constraint: %', SQLERRM;
        END;
    END IF;
END $$;

-- 2. Fix blood_banks foreign key relationships
DO $$
BEGIN
    -- Check if 'user_id' column exists
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'public'
        AND table_name = 'blood_banks'
        AND column_name = 'user_id'
    ) THEN
        ALTER TABLE public.blood_banks
        ADD COLUMN user_id UUID REFERENCES auth.users(id) ON DELETE CASCADE;
        
        RAISE NOTICE 'Added user_id column to blood_banks table';
    END IF;

    -- Update any foreign key constraint to ensure proper relationships
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conname = 'blood_banks_user_id_fkey'
    ) THEN
        BEGIN
            ALTER TABLE public.blood_banks DROP CONSTRAINT IF EXISTS blood_banks_user_id_fkey;
            
            ALTER TABLE public.blood_banks
            ADD CONSTRAINT blood_banks_user_id_fkey
            FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
            
            RAISE NOTICE 'Added foreign key constraint between blood_banks and auth.users';
        EXCEPTION WHEN OTHERS THEN
            RAISE NOTICE 'Could not add foreign key constraint: %', SQLERRM;
        END;
    END IF;
END $$;

-- 3. Fix hospitals foreign key relationships
DO $$
BEGIN
    -- Check if 'user_id' column exists
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'public'
        AND table_name = 'hospitals'
        AND column_name = 'user_id'
    ) THEN
        ALTER TABLE public.hospitals
        ADD COLUMN user_id UUID REFERENCES auth.users(id) ON DELETE CASCADE;
        
        RAISE NOTICE 'Added user_id column to hospitals table';
    END IF;

    -- Update any foreign key constraint to ensure proper relationships
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conname = 'hospitals_user_id_fkey'
    ) THEN
        BEGIN
            ALTER TABLE public.hospitals DROP CONSTRAINT IF EXISTS hospitals_user_id_fkey;
            
            ALTER TABLE public.hospitals
            ADD CONSTRAINT hospitals_user_id_fkey
            FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
            
            RAISE NOTICE 'Added foreign key constraint between hospitals and auth.users';
        EXCEPTION WHEN OTHERS THEN
            RAISE NOTICE 'Could not add foreign key constraint: %', SQLERRM;
        END;
    END IF;
END $$;

-- 4. Fix scheduled_donations structure
DO $$
BEGIN
    -- Add composite_id column for unique identification
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'public'
        AND table_name = 'scheduled_donations'
        AND column_name = 'composite_id'
    ) THEN
        -- Add the composite_id column
        ALTER TABLE public.scheduled_donations
        ADD COLUMN composite_id TEXT;
        
        -- Populate existing rows with a composite ID
        UPDATE public.scheduled_donations
        SET composite_id = id::text || '-' || donor_id::text
        WHERE composite_id IS NULL;
        
        -- Make it unique
        ALTER TABLE public.scheduled_donations
        ADD CONSTRAINT scheduled_donations_composite_id_key UNIQUE (composite_id);
        
        RAISE NOTICE 'Added composite_id column to scheduled_donations table';
    END IF;

    -- Add facility_type column
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'public'
        AND table_name = 'scheduled_donations'
        AND column_name = 'facility_type'
    ) THEN
        ALTER TABLE public.scheduled_donations
        ADD COLUMN facility_type TEXT DEFAULT 'blood_bank' CHECK (facility_type IN ('blood_bank', 'hospital'));
        
        RAISE NOTICE 'Added facility_type column to scheduled_donations table';
    END IF;

    -- Add hospital_id column if it doesn't exist (for hospital donations)
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'public'
        AND table_name = 'scheduled_donations'
        AND column_name = 'hospital_id'
    ) THEN
        ALTER TABLE public.scheduled_donations
        ADD COLUMN hospital_id UUID;
        
        RAISE NOTICE 'Added hospital_id column to scheduled_donations table';
    END IF;

    -- Add foreign key constraint to hospitals if it doesn't exist
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conname = 'scheduled_donations_hospital_id_fkey'
    ) THEN
        BEGIN
            ALTER TABLE public.scheduled_donations DROP CONSTRAINT IF EXISTS scheduled_donations_hospital_id_fkey;
            
            ALTER TABLE public.scheduled_donations
            ADD CONSTRAINT scheduled_donations_hospital_id_fkey
            FOREIGN KEY (hospital_id) REFERENCES public.hospitals(id) ON DELETE CASCADE;
            
            RAISE NOTICE 'Added foreign key constraint between scheduled_donations and hospitals';
        EXCEPTION WHEN OTHERS THEN
            RAISE NOTICE 'Could not add foreign key constraint: %', SQLERRM;
        END;
    END IF;
END $$;

-- 5. Fix hospital_donation_slots table
DO $$
BEGIN
    -- Add day_of_week column if it doesn't exist
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'public'
        AND table_name = 'hospital_donation_slots'
        AND column_name = 'day_of_week'
    ) THEN
        ALTER TABLE public.hospital_donation_slots
        ADD COLUMN day_of_week TEXT;
        
        RAISE NOTICE 'Added day_of_week column to hospital_donation_slots table';
    END IF;

    -- Check constraint for day_of_week
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conname = 'hospital_donation_slots_day_of_week_check'
    ) THEN
        BEGIN
            ALTER TABLE public.hospital_donation_slots
            ADD CONSTRAINT hospital_donation_slots_day_of_week_check
            CHECK (day_of_week IN ('Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'));
            
            RAISE NOTICE 'Added check constraint for day_of_week in hospital_donation_slots';
        EXCEPTION WHEN OTHERS THEN
            RAISE NOTICE 'Could not add check constraint: %', SQLERRM;
        END;
    END IF;
END $$;

-- 6. Fix blood_bank_slots table
DO $$
BEGIN
    -- Add day_of_week column if it doesn't exist
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'public'
        AND table_name = 'blood_bank_slots'
        AND column_name = 'day_of_week'
    ) THEN
        ALTER TABLE public.blood_bank_slots
        ADD COLUMN day_of_week TEXT;
        
        RAISE NOTICE 'Added day_of_week column to blood_bank_slots table';
    END IF;

    -- Check constraint for day_of_week
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conname = 'blood_bank_slots_day_of_week_check'
    ) THEN
        BEGIN
            ALTER TABLE public.blood_bank_slots
            ADD CONSTRAINT blood_bank_slots_day_of_week_check
            CHECK (day_of_week IN ('Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'));
            
            RAISE NOTICE 'Added check constraint for day_of_week in blood_bank_slots';
        EXCEPTION WHEN OTHERS THEN
            RAISE NOTICE 'Could not add check constraint: %', SQLERRM;
        END;
    END IF;
END $$;

-- Fix get_available_slots function to correctly handle both blood banks and hospitals
CREATE OR REPLACE FUNCTION get_available_slots(
    p_facility_id UUID,
    p_date DATE,
    p_facility_type TEXT DEFAULT 'blood_bank'
)
RETURNS TABLE (
    slot_id UUID,
    slot_time TEXT,
    available BOOLEAN
)
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
    v_day_of_week TEXT;
BEGIN
    -- Get the day of week for the provided date as text ('Monday', 'Tuesday', etc.)
    SELECT TRIM(TO_CHAR(p_date, 'Day')) INTO v_day_of_week;
    
    IF p_facility_type = 'blood_bank' THEN
        RETURN QUERY
        SELECT 
            s.id as slot_id,
            to_char(s.start_time, 'HH24:MI') as slot_time,
            (
                -- Check if the slot is available (not fully booked)
                SELECT COUNT(*) < s.capacity
                FROM scheduled_donations sd
                WHERE sd.blood_bank_id = p_facility_id
                AND DATE(sd.scheduled_date) = p_date
                AND to_char(sd.scheduled_date::time, 'HH24:MI') = to_char(s.start_time, 'HH24:MI')
                AND sd.status NOT IN ('cancelled', 'rejected')
            ) as available
        FROM 
            blood_bank_slots s
        WHERE 
            s.blood_bank_id = p_facility_id
            AND s.day_of_week = v_day_of_week
        ORDER BY
            s.start_time;
    ELSIF p_facility_type = 'hospital' THEN
        RETURN QUERY
        SELECT 
            s.id as slot_id,
            to_char(s.start_time, 'HH24:MI') as slot_time,
            (
                -- Check if the slot is available (not fully booked)
                SELECT COUNT(*) < s.capacity
                FROM scheduled_donations sd
                WHERE sd.hospital_id = p_facility_id
                AND DATE(sd.scheduled_date) = p_date
                AND to_char(sd.scheduled_date::time, 'HH24:MI') = to_char(s.start_time, 'HH24:MI')
                AND sd.status NOT IN ('cancelled', 'rejected')
            ) as available
        FROM 
            hospital_donation_slots s
        WHERE 
            s.hospital_id = p_facility_id
            AND s.day_of_week = v_day_of_week
        ORDER BY
            s.start_time;
    END IF;
END;
$$;

-- Grant permissions for the function to be used by authenticated users
GRANT EXECUTE ON FUNCTION get_available_slots(UUID, DATE, TEXT) TO authenticated;

-- Fix RLS policies for scheduled_donations to support both blood banks and hospitals
DROP POLICY IF EXISTS "All users can view scheduled donations" ON public.scheduled_donations;
CREATE POLICY "All users can view scheduled donations"
    ON public.scheduled_donations
    FOR SELECT
    USING (true);

DROP POLICY IF EXISTS "Donors can insert their scheduled donations" ON public.scheduled_donations;
CREATE POLICY "Donors can insert their scheduled donations"
    ON public.scheduled_donations
    FOR INSERT
    WITH CHECK (donor_id IN (SELECT id FROM public.donors WHERE user_id = auth.uid()));

DROP POLICY IF EXISTS "Donors can update their scheduled donations" ON public.scheduled_donations;
CREATE POLICY "Donors can update their scheduled donations"
    ON public.scheduled_donations
    FOR UPDATE
    USING (donor_id IN (SELECT id FROM public.donors WHERE user_id = auth.uid()));

DROP POLICY IF EXISTS "Blood banks can view their scheduled donations" ON public.scheduled_donations;
CREATE POLICY "Blood banks can view their scheduled donations"
    ON public.scheduled_donations
    FOR SELECT
    USING (blood_bank_id IN (SELECT id FROM public.blood_banks WHERE user_id = auth.uid()));

DROP POLICY IF EXISTS "Hospitals can view their scheduled donations" ON public.scheduled_donations;
CREATE POLICY "Hospitals can view their scheduled donations"
    ON public.scheduled_donations
    FOR SELECT
    USING (hospital_id IN (SELECT id FROM public.hospitals WHERE user_id = auth.uid()));

-- Create indexes for performance
CREATE INDEX IF NOT EXISTS idx_scheduled_donations_facility_type ON public.scheduled_donations(facility_type);
CREATE INDEX IF NOT EXISTS idx_scheduled_donations_composite_id ON public.scheduled_donations(composite_id);
CREATE INDEX IF NOT EXISTS idx_scheduled_donations_hospital_id ON public.scheduled_donations(hospital_id);
CREATE INDEX IF NOT EXISTS idx_blood_bank_slots_day_of_week ON public.blood_bank_slots(day_of_week);
CREATE INDEX IF NOT EXISTS idx_hospital_donation_slots_day_of_week ON public.hospital_donation_slots(day_of_week); 