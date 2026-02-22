-- This migration ensures all donation-related tables have the correct structure and relationships
-- for displaying scheduled donations on the donor dashboard

-- 1. Fix scheduled_donations table
DO $$
BEGIN
    -- Add scheduled_date column if it doesn't exist
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'scheduled_donations' 
        AND column_name = 'scheduled_date'
    ) THEN
        ALTER TABLE public.scheduled_donations 
        ADD COLUMN scheduled_date TIMESTAMP WITH TIME ZONE DEFAULT NOW();
    END IF;

    -- Add blood_bank_id column if it doesn't exist
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'scheduled_donations' 
        AND column_name = 'blood_bank_id'
    ) THEN
        ALTER TABLE public.scheduled_donations 
        ADD COLUMN blood_bank_id UUID;
    END IF;

    -- Add donor_id column if it doesn't exist
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'scheduled_donations' 
        AND column_name = 'donor_id'
    ) THEN
        ALTER TABLE public.scheduled_donations 
        ADD COLUMN donor_id UUID;
    END IF;

    -- Add status column if it doesn't exist
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'scheduled_donations' 
        AND column_name = 'status'
    ) THEN
        ALTER TABLE public.scheduled_donations 
        ADD COLUMN status TEXT DEFAULT 'pending';
    END IF;

    -- Add notes column if it doesn't exist
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'scheduled_donations' 
        AND column_name = 'notes'
    ) THEN
        ALTER TABLE public.scheduled_donations 
        ADD COLUMN notes TEXT;
    END IF;

    -- Add foreign key constraint to blood_banks if it doesn't exist
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint 
        WHERE conname = 'scheduled_donations_blood_bank_id_fkey'
    ) THEN
        BEGIN
            -- First remove any existing constraint with the same name
            ALTER TABLE public.scheduled_donations DROP CONSTRAINT IF EXISTS scheduled_donations_blood_bank_id_fkey;
        EXCEPTION WHEN OTHERS THEN
            RAISE NOTICE 'Could not drop constraint: %', SQLERRM;
        END;
        
        BEGIN
            ALTER TABLE public.scheduled_donations 
            ADD CONSTRAINT scheduled_donations_blood_bank_id_fkey 
            FOREIGN KEY (blood_bank_id) REFERENCES public.blood_banks(id) ON DELETE CASCADE;
            
            RAISE NOTICE 'Added foreign key constraint between scheduled_donations and blood_banks';
        EXCEPTION WHEN OTHERS THEN
            RAISE NOTICE 'Could not add foreign key constraint: %', SQLERRM;
        END;
    END IF;

    -- Add foreign key constraint to donors if it doesn't exist
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint 
        WHERE conname = 'scheduled_donations_donor_id_fkey'
    ) THEN
        BEGIN
            -- First remove any existing constraint with the same name
            ALTER TABLE public.scheduled_donations DROP CONSTRAINT IF EXISTS scheduled_donations_donor_id_fkey;
        EXCEPTION WHEN OTHERS THEN
            RAISE NOTICE 'Could not drop constraint: %', SQLERRM;
        END;
        
        BEGIN
            ALTER TABLE public.scheduled_donations 
            ADD CONSTRAINT scheduled_donations_donor_id_fkey 
            FOREIGN KEY (donor_id) REFERENCES public.donors(id) ON DELETE CASCADE;
            
            RAISE NOTICE 'Added foreign key constraint between scheduled_donations and donors';
        EXCEPTION WHEN OTHERS THEN
            RAISE NOTICE 'Could not add foreign key constraint: %', SQLERRM;
        END;
    END IF;
END $$;

-- 2. Fix hospital_donations table
DO $$
BEGIN
    -- Add scheduled_date column if it doesn't exist
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'hospital_donations' 
        AND column_name = 'scheduled_date'
    ) THEN
        ALTER TABLE public.hospital_donations 
        ADD COLUMN scheduled_date TIMESTAMP WITH TIME ZONE;
        
        -- Set scheduled_date to donation_date for existing records
        UPDATE public.hospital_donations SET scheduled_date = donation_date WHERE scheduled_date IS NULL;
    END IF;

    -- Add hospital_id column if it doesn't exist
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'hospital_donations' 
        AND column_name = 'hospital_id'
    ) THEN
        ALTER TABLE public.hospital_donations 
        ADD COLUMN hospital_id UUID;
    END IF;

    -- Add donor_id column if it doesn't exist
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'hospital_donations' 
        AND column_name = 'donor_id'
    ) THEN
        ALTER TABLE public.hospital_donations 
        ADD COLUMN donor_id UUID;
    END IF;

    -- Add slot_id column if it doesn't exist
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'hospital_donations' 
        AND column_name = 'slot_id'
    ) THEN
        ALTER TABLE public.hospital_donations 
        ADD COLUMN slot_id UUID;
    END IF;

    -- Add status column if it doesn't exist
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'hospital_donations' 
        AND column_name = 'status'
    ) THEN
        ALTER TABLE public.hospital_donations 
        ADD COLUMN status TEXT DEFAULT 'pending';
    END IF;

    -- Add notes column if it doesn't exist
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'hospital_donations' 
        AND column_name = 'notes'
    ) THEN
        ALTER TABLE public.hospital_donations 
        ADD COLUMN notes TEXT;
    END IF;

    -- Add foreign key constraint to hospitals if it doesn't exist
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint 
        WHERE conname = 'hospital_donations_hospital_id_fkey'
    ) THEN
        BEGIN
            -- First remove any existing constraint with the same name
            ALTER TABLE public.hospital_donations DROP CONSTRAINT IF EXISTS hospital_donations_hospital_id_fkey;
        EXCEPTION WHEN OTHERS THEN
            RAISE NOTICE 'Could not drop constraint: %', SQLERRM;
        END;
        
        BEGIN
            ALTER TABLE public.hospital_donations 
            ADD CONSTRAINT hospital_donations_hospital_id_fkey 
            FOREIGN KEY (hospital_id) REFERENCES public.hospitals(id) ON DELETE CASCADE;
            
            RAISE NOTICE 'Added foreign key constraint between hospital_donations and hospitals';
        EXCEPTION WHEN OTHERS THEN
            RAISE NOTICE 'Could not add foreign key constraint: %', SQLERRM;
        END;
    END IF;

    -- Add foreign key constraint to donors if it doesn't exist
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint 
        WHERE conname = 'hospital_donations_donor_id_fkey'
    ) THEN
        BEGIN
            -- First remove any existing constraint with the same name
            ALTER TABLE public.hospital_donations DROP CONSTRAINT IF EXISTS hospital_donations_donor_id_fkey;
        EXCEPTION WHEN OTHERS THEN
            RAISE NOTICE 'Could not drop constraint: %', SQLERRM;
        END;
        
        BEGIN
            ALTER TABLE public.hospital_donations 
            ADD CONSTRAINT hospital_donations_donor_id_fkey 
            FOREIGN KEY (donor_id) REFERENCES public.donors(id) ON DELETE CASCADE;
            
            RAISE NOTICE 'Added foreign key constraint between hospital_donations and donors';
        EXCEPTION WHEN OTHERS THEN
            RAISE NOTICE 'Could not add foreign key constraint: %', SQLERRM;
        END;
    END IF;
END $$;

-- Create indexes for better performance
CREATE INDEX IF NOT EXISTS idx_scheduled_donations_donor_id ON public.scheduled_donations(donor_id);
CREATE INDEX IF NOT EXISTS idx_scheduled_donations_blood_bank_id ON public.scheduled_donations(blood_bank_id);
CREATE INDEX IF NOT EXISTS idx_scheduled_donations_scheduled_date ON public.scheduled_donations(scheduled_date);

CREATE INDEX IF NOT EXISTS idx_hospital_donations_donor_id ON public.hospital_donations(donor_id);
CREATE INDEX IF NOT EXISTS idx_hospital_donations_hospital_id ON public.hospital_donations(hospital_id);
CREATE INDEX IF NOT EXISTS idx_hospital_donations_scheduled_date ON public.hospital_donations(scheduled_date);

-- Enable RLS on donation tables
ALTER TABLE public.scheduled_donations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.hospital_donations ENABLE ROW LEVEL SECURITY;

-- Add RLS policies for scheduled_donations if they don't exist
DROP POLICY IF EXISTS "Donors can view their scheduled donations" ON public.scheduled_donations;
CREATE POLICY "Donors can view their scheduled donations"
    ON public.scheduled_donations
    FOR SELECT
    USING (donor_id::text = (SELECT donor_id FROM public.donors WHERE user_id = auth.uid())::text);

DROP POLICY IF EXISTS "Donors can update their scheduled donations" ON public.scheduled_donations;
CREATE POLICY "Donors can update their scheduled donations"
    ON public.scheduled_donations
    FOR UPDATE
    USING (donor_id::text = (SELECT donor_id FROM public.donors WHERE user_id = auth.uid())::text);

-- Add RLS policies for hospital_donations if they don't exist
DROP POLICY IF EXISTS "Donors can view their hospital donations" ON public.hospital_donations;
CREATE POLICY "Donors can view their hospital donations"
    ON public.hospital_donations
    FOR SELECT
    USING (donor_id::text = (SELECT donor_id FROM public.donors WHERE user_id = auth.uid())::text);

DROP POLICY IF EXISTS "Donors can update their hospital donations" ON public.hospital_donations;
CREATE POLICY "Donors can update their hospital donations"
    ON public.hospital_donations
    FOR UPDATE
    USING (donor_id::text = (SELECT donor_id FROM public.donors WHERE user_id = auth.uid())::text); 