-- Complete reset of Row Level Security for the blood_banks table

-- First, disable RLS on the table
ALTER TABLE public.blood_banks DISABLE ROW LEVEL SECURITY;

-- Drop all existing policies (use anonymous block to prevent errors if policies don't exist)
DO $$
BEGIN
    -- Drop the current policies that might be causing issues
    BEGIN
        DROP POLICY IF EXISTS "Anyone can view blood banks" ON public.blood_banks;
    EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE 'Error dropping policy: %', SQLERRM;
    END;
    
    BEGIN
        DROP POLICY IF EXISTS "Anyone can create blood banks" ON public.blood_banks;
    EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE 'Error dropping policy: %', SQLERRM;
    END;
    
    BEGIN
        DROP POLICY IF EXISTS "Users can update their own blood banks" ON public.blood_banks;
    EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE 'Error dropping policy: %', SQLERRM;
    END;
    
    BEGIN
        DROP POLICY IF EXISTS "Users can delete their own blood banks" ON public.blood_banks;
    EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE 'Error dropping policy: %', SQLERRM;
    END;
    
    BEGIN
        DROP POLICY IF EXISTS "Users can manage their own blood banks" ON public.blood_banks;
    EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE 'Error dropping policy: %', SQLERRM;
    END;
    
    BEGIN
        DROP POLICY IF EXISTS "Allow authenticated users to create blood banks" ON public.blood_banks;
    EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE 'Error dropping policy: %', SQLERRM;
    END;
    
    RAISE NOTICE 'All policies dropped';
END $$;

-- Re-enable RLS
ALTER TABLE public.blood_banks ENABLE ROW LEVEL SECURITY;

-- Create completely new policies with simpler names

-- Service role gets full access (for admin operations)
DO $$
BEGIN
    CREATE POLICY "service_role_all_access"
    ON public.blood_banks
    FOR ALL
    TO service_role
    USING (true)
    WITH CHECK (true);
    
    RAISE NOTICE 'Created service_role access policy';
END $$;

-- Everyone can view all blood banks
DO $$
BEGIN
    CREATE POLICY "public_select_access"
    ON public.blood_banks
    FOR SELECT
    TO anon, authenticated
    USING (true);
    
    RAISE NOTICE 'Created public select policy';
END $$;

-- Authenticated users can insert new blood banks
DO $$
BEGIN
    CREATE POLICY "auth_insert_access"
    ON public.blood_banks
    FOR INSERT
    TO authenticated
    WITH CHECK (true);
    
    RAISE NOTICE 'Created authenticated insert policy';
END $$;

-- Users can only update/delete their own blood banks
DO $$
BEGIN
    CREATE POLICY "owner_update_access"
    ON public.blood_banks
    FOR UPDATE
    TO authenticated
    USING (user_id = auth.uid());
    
    RAISE NOTICE 'Created owner update policy';
END $$;

DO $$
BEGIN
    CREATE POLICY "owner_delete_access"
    ON public.blood_banks
    FOR DELETE
    TO authenticated
    USING (user_id = auth.uid());
    
    RAISE NOTICE 'Created owner delete policy';
END $$;

-- Create direct access for users who haven't set user_id yet (temporary migration fix)
DO $$
BEGIN
    CREATE POLICY "null_user_id_update_access"
    ON public.blood_banks
    FOR UPDATE
    TO authenticated
    USING (user_id IS NULL);
    
    RAISE NOTICE 'Created null user_id update policy';
END $$;

-- Also confirm that latitude/longitude are nullable to allow form submission
DO $$
BEGIN
    -- Try to make latitude/longitude NOT NULL constraints nullable
    BEGIN
        ALTER TABLE public.blood_banks ALTER COLUMN latitude DROP NOT NULL;
    EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE 'Latitude already nullable: %', SQLERRM;
    END;
    
    BEGIN
        ALTER TABLE public.blood_banks ALTER COLUMN longitude DROP NOT NULL;
    EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE 'Longitude already nullable: %', SQLERRM;
    END;
    
    RAISE NOTICE 'Confirmed latitude/longitude constraint adjustments';
END $$; 