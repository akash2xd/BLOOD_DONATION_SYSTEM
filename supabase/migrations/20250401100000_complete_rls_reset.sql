-- Complete reset of Row Level Security for the blood_banks table
-- This is a more drastic approach that:
-- 1. First disables ALL RLS
-- 2. Drops ALL existing policies by name pattern matching 
-- 3. Creates minimal policies with guaranteed unique names

-- STEP 1: First completely disable RLS on all relevant tables
DO $$
BEGIN
    -- Disable RLS on blood_banks
    BEGIN
        ALTER TABLE public.blood_banks DISABLE ROW LEVEL SECURITY;
        RAISE NOTICE 'Disabled RLS on blood_banks';
    EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE 'Could not disable RLS on blood_banks: %', SQLERRM;
    END;
    
    -- Disable RLS on blood_inventory
    BEGIN
        ALTER TABLE public.blood_inventory DISABLE ROW LEVEL SECURITY;
        RAISE NOTICE 'Disabled RLS on blood_inventory';
    EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE 'Could not disable RLS on blood_inventory: %', SQLERRM;
    END;
END $$;

-- STEP 2: Drop ALL policies from both tables using pattern matching
DO $$
DECLARE
    policy_record RECORD;
BEGIN
    -- Get and drop all blood_banks policies 
    FOR policy_record IN
        SELECT policyname
        FROM pg_policies
        WHERE tablename = 'blood_banks'
    LOOP
        EXECUTE format('DROP POLICY IF EXISTS %I ON public.blood_banks', policy_record.policyname);
        RAISE NOTICE 'Dropped blood_banks policy: %', policy_record.policyname;
    END LOOP;
    
    -- Get and drop all blood_inventory policies
    FOR policy_record IN
        SELECT policyname
        FROM pg_policies
        WHERE tablename = 'blood_inventory'
    LOOP
        EXECUTE format('DROP POLICY IF EXISTS %I ON public.blood_inventory', policy_record.policyname);
        RAISE NOTICE 'Dropped blood_inventory policy: %', policy_record.policyname;
    END LOOP;
END $$;

-- STEP 3: Setup the trigger for user_id if it doesn't exist
-- Create function for trigger
CREATE OR REPLACE FUNCTION public.set_blood_bank_user_id()
RETURNS TRIGGER AS $$
BEGIN
    -- If user_id is NULL, set it to the current user ID
    IF NEW.user_id IS NULL THEN
        NEW.user_id := auth.uid();
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Drop and recreate trigger
DROP TRIGGER IF EXISTS set_blood_bank_user_id_trigger ON public.blood_banks;

CREATE TRIGGER set_blood_bank_user_id_trigger
BEFORE INSERT ON public.blood_banks
FOR EACH ROW
EXECUTE FUNCTION public.set_blood_bank_user_id();

-- STEP 4: Re-enable RLS on both tables
DO $$
BEGIN
    -- Enable RLS on blood_banks
    ALTER TABLE public.blood_banks ENABLE ROW LEVEL SECURITY;
    RAISE NOTICE 'Enabled RLS on blood_banks';
    
    -- Enable RLS on blood_inventory
    ALTER TABLE public.blood_inventory ENABLE ROW LEVEL SECURITY;
    RAISE NOTICE 'Enabled RLS on blood_inventory';
END $$;

-- STEP 5: Create new policies with timestamp in name to ensure uniqueness
DO $$
DECLARE
    timestamp_suffix TEXT := to_char(now(), 'YYYYMMDDHH24MISS');
BEGIN
    -- Create select policy for blood_banks
    EXECUTE format('
        CREATE POLICY bb_select_%s 
        ON public.blood_banks
        FOR SELECT 
        TO anon, authenticated
        USING (true)
    ', timestamp_suffix);
    
    -- Create insert policy for blood_banks - completely permissive
    EXECUTE format('
        CREATE POLICY bb_insert_%s
        ON public.blood_banks
        FOR INSERT
        TO authenticated
        WITH CHECK (true)
    ', timestamp_suffix);
    
    -- Create update policy for blood_banks
    EXECUTE format('
        CREATE POLICY bb_update_%s
        ON public.blood_banks
        FOR UPDATE
        TO authenticated
        USING (user_id = auth.uid() OR user_id IS NULL)
    ', timestamp_suffix);
    
    -- Create delete policy for blood_banks
    EXECUTE format('
        CREATE POLICY bb_delete_%s
        ON public.blood_banks
        FOR DELETE
        TO authenticated
        USING (user_id = auth.uid())
    ', timestamp_suffix);
    
    RAISE NOTICE 'Created new blood_banks policies with timestamp suffix: %', timestamp_suffix;
    
    -- Create select policy for blood_inventory
    EXECUTE format('
        CREATE POLICY bi_select_%s
        ON public.blood_inventory
        FOR SELECT
        TO anon, authenticated
        USING (true)
    ', timestamp_suffix);
    
    -- Create insert/update/delete policy for blood_inventory
    EXECUTE format('
        CREATE POLICY bi_crud_%s
        ON public.blood_inventory
        FOR ALL
        TO authenticated
        USING (
            blood_bank_id IN (
                SELECT id FROM public.blood_banks
                WHERE user_id = auth.uid() OR user_id IS NULL
            )
        )
        WITH CHECK (
            blood_bank_id IN (
                SELECT id FROM public.blood_banks
                WHERE user_id = auth.uid() OR user_id IS NULL
            )
        )
    ', timestamp_suffix);
    
    RAISE NOTICE 'Created new blood_inventory policies with timestamp suffix: %', timestamp_suffix;
END $$;

-- STEP 6: Grant all privileges to authenticated users
DO $$
BEGIN
    GRANT ALL ON public.blood_banks TO authenticated;
    GRANT ALL ON public.blood_inventory TO authenticated;
    RAISE NOTICE 'Granted ALL privileges on tables to authenticated users';
END $$; 