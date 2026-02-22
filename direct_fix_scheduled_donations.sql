-- Direct fix for scheduled_donations table columns
-- Execute this directly in the Supabase SQL Editor

DO $$
BEGIN
    -- Ensure scheduled_date column exists
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'scheduled_donations' 
        AND column_name = 'scheduled_date'
    ) THEN
        ALTER TABLE public.scheduled_donations 
        ADD COLUMN scheduled_date TIMESTAMP WITH TIME ZONE DEFAULT NOW();
    END IF;

    -- Add slot_time column if it doesn't exist (for displaying time separately)
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'scheduled_donations' 
        AND column_name = 'slot_time'
    ) THEN
        -- First add the column
        ALTER TABLE public.scheduled_donations 
        ADD COLUMN slot_time TIME;
        
        -- Then populate it from scheduled_date for existing records
        UPDATE public.scheduled_donations
        SET slot_time = scheduled_date::time
        WHERE slot_time IS NULL AND scheduled_date IS NOT NULL;
    END IF;

    -- Ensure hospital_donations has slot_time for consistency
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
    
    -- Log what we've done
    RAISE NOTICE 'Scheduled donations columns have been fixed';
END $$; 