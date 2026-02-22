-- Fix Row Level Security (RLS) policies for blood_banks table

-- First, check the existing policies and add what's missing
DO $$
BEGIN
    -- Allow authenticated users to create (insert) blood banks
    DROP POLICY IF EXISTS "Allow authenticated users to create blood banks" ON public.blood_banks;
    CREATE POLICY "Allow authenticated users to create blood banks" 
    ON public.blood_banks
    FOR INSERT TO authenticated
    WITH CHECK (true);  -- Initially allow any authenticated user to create a blood bank
    
    RAISE NOTICE 'Created policy for authenticated users to insert blood banks';
    
    -- Allow users to manage their own blood banks based on user_id
    -- This will be used for updates and deletes
    DROP POLICY IF EXISTS "Users can manage their own blood banks" ON public.blood_banks;
    
    -- Check if user_id column exists before creating policy that depends on it
    IF EXISTS (
        SELECT 1
        FROM information_schema.columns
        WHERE table_schema = 'public'
        AND table_name = 'blood_banks'
        AND column_name = 'user_id'
    ) THEN
        CREATE POLICY "Users can manage their own blood banks"
        ON public.blood_banks
        FOR ALL TO authenticated
        USING (user_id = auth.uid())
        WITH CHECK (user_id = auth.uid());
        
        RAISE NOTICE 'Created policy for users to manage their own blood banks';
    END IF;
    
    -- Ensure the select policy exists
    DROP POLICY IF EXISTS "Anyone can view blood banks" ON public.blood_banks;
    CREATE POLICY "Anyone can view blood banks"
    ON public.blood_banks
    FOR SELECT TO authenticated
    USING (true);
    
    RAISE NOTICE 'Created policy for anyone to view blood banks';
END $$;

-- For the blood_inventory table, ensure proper policies
DO $$
BEGIN
    -- Allow users to insert into inventory when they own the blood bank
    DROP POLICY IF EXISTS "Users can manage their blood bank inventory" ON public.blood_inventory;
    
    IF EXISTS (
        SELECT 1
        FROM information_schema.columns
        WHERE table_schema = 'public'
        AND table_name = 'blood_banks'
        AND column_name = 'user_id'
    ) THEN
        CREATE POLICY "Users can manage their blood bank inventory"
        ON public.blood_inventory
        FOR ALL TO authenticated
        USING (
            blood_bank_id IN (
                SELECT id FROM public.blood_banks 
                WHERE user_id = auth.uid()
            )
        )
        WITH CHECK (
            blood_bank_id IN (
                SELECT id FROM public.blood_banks 
                WHERE user_id = auth.uid()
            )
        );
        
        RAISE NOTICE 'Created policy for users to manage their blood bank inventory';
    END IF;
    
    -- Ensure the select policy exists
    DROP POLICY IF EXISTS "Anyone can view blood inventory" ON public.blood_inventory;
    CREATE POLICY "Anyone can view blood inventory"
    ON public.blood_inventory
    FOR SELECT TO authenticated
    USING (true);
    
    RAISE NOTICE 'Created policy for anyone to view blood inventory';
END $$; 