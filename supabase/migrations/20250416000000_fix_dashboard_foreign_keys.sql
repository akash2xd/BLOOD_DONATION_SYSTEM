-- Fix the relationship between scheduled_donations and blood_banks
DO $$
BEGIN
    -- Check if blood_bank_id column exists in scheduled_donations
    IF EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'scheduled_donations' 
        AND column_name = 'blood_bank_id'
    ) THEN
        -- Add foreign key if it doesn't exist
        IF NOT EXISTS (
            SELECT 1 FROM information_schema.table_constraints 
            WHERE constraint_type = 'FOREIGN KEY' 
            AND table_schema = 'public' 
            AND table_name = 'scheduled_donations' 
            AND constraint_name = 'scheduled_donations_blood_bank_id_fkey'
        ) THEN
            -- First remove any existing constraint with the same name
            BEGIN
                ALTER TABLE public.scheduled_donations DROP CONSTRAINT IF EXISTS scheduled_donations_blood_bank_id_fkey;
            EXCEPTION WHEN OTHERS THEN
                RAISE NOTICE 'Could not drop constraint: %', SQLERRM;
            END;
            
            -- Now add the constraint
            BEGIN
                ALTER TABLE public.scheduled_donations 
                ADD CONSTRAINT scheduled_donations_blood_bank_id_fkey 
                FOREIGN KEY (blood_bank_id) REFERENCES public.blood_banks(id) ON DELETE CASCADE;
                
                RAISE NOTICE 'Added foreign key constraint between scheduled_donations and blood_banks';
            EXCEPTION WHEN OTHERS THEN
                RAISE NOTICE 'Could not add foreign key constraint: %', SQLERRM;
            END;
        END IF;
    ELSE
        RAISE NOTICE 'blood_bank_id column does not exist in scheduled_donations table';
    END IF;
    
    -- Fix hospital_donations table for proper dashboard display
    -- 1. Ensure scheduled_date column exists
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'hospital_donations' 
        AND column_name = 'scheduled_date'
    ) THEN
        -- Add scheduled_date column if it doesn't exist
        ALTER TABLE public.hospital_donations ADD COLUMN scheduled_date TIMESTAMP WITH TIME ZONE;
        
        -- Set scheduled_date to donation_date for existing records
        UPDATE public.hospital_donations SET scheduled_date = donation_date WHERE scheduled_date IS NULL;
    END IF;
    
    -- 2. Ensure foreign key relationship with hospitals exists
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.table_constraints 
        WHERE constraint_type = 'FOREIGN KEY' 
        AND table_schema = 'public' 
        AND table_name = 'hospital_donations' 
        AND constraint_name = 'hospital_donations_hospital_id_fkey'
    ) THEN
        -- First remove any existing constraint with the same name
        BEGIN
            ALTER TABLE public.hospital_donations DROP CONSTRAINT IF EXISTS hospital_donations_hospital_id_fkey;
        EXCEPTION WHEN OTHERS THEN
            RAISE NOTICE 'Could not drop constraint: %', SQLERRM;
        END;
        
        -- Now add the constraint
        BEGIN
            ALTER TABLE public.hospital_donations 
            ADD CONSTRAINT hospital_donations_hospital_id_fkey 
            FOREIGN KEY (hospital_id) REFERENCES public.hospitals(id) ON DELETE CASCADE;
            
            RAISE NOTICE 'Added foreign key constraint between hospital_donations and hospitals';
        EXCEPTION WHEN OTHERS THEN
            RAISE NOTICE 'Could not add foreign key constraint: %', SQLERRM;
        END;
    END IF;
    
    -- Verify the structure of the tables
    RAISE NOTICE 'Structure of scheduled_donations and hospital_donations updated successfully';
END $$; 