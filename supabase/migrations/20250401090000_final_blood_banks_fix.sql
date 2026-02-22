-- Final fix for blood_banks RLS issues
-- This migration takes a completely different approach by:
-- 1. Temporarily disabling RLS to allow operations
-- 2. Setting up minimal required policies 
-- 3. Using triggers to handle user_id insertion automatically

-- Step 1: Disable RLS completely to prevent any further issues
ALTER TABLE public.blood_banks DISABLE ROW LEVEL SECURITY;

-- Make sure all columns exist and are correctly configured
DO $$
DECLARE
    column_exists BOOLEAN;
BEGIN
    -- Add user_id column if missing
    SELECT EXISTS (
        SELECT 1
        FROM information_schema.columns
        WHERE table_schema = 'public'
        AND table_name = 'blood_banks'
        AND column_name = 'user_id'
    ) INTO column_exists;
    
    IF NOT column_exists THEN
        ALTER TABLE public.blood_banks ADD COLUMN user_id UUID REFERENCES auth.users(id);
        RAISE NOTICE 'Added user_id column';
    END IF;
    
    -- Modify latitude/longitude constraints to be nullable
    BEGIN
        ALTER TABLE public.blood_banks ALTER COLUMN latitude DROP NOT NULL;
        ALTER TABLE public.blood_banks ALTER COLUMN longitude DROP NOT NULL;
        RAISE NOTICE 'Made latitude/longitude nullable';
    EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE 'Columns already nullable or other error: %', SQLERRM;
    END;
END $$;

-- Step 2: Create trigger function to set user_id automatically on insert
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

-- Step 3: Drop existing trigger if it exists
DROP TRIGGER IF EXISTS set_blood_bank_user_id_trigger ON public.blood_banks;

-- Step 4: Create the trigger
CREATE TRIGGER set_blood_bank_user_id_trigger
BEFORE INSERT ON public.blood_banks
FOR EACH ROW
EXECUTE FUNCTION public.set_blood_bank_user_id();

-- Wrap notice in DO block
DO $$
BEGIN
    RAISE NOTICE 'Created trigger to automatically set user_id on insert';
END $$;

-- Step 5: Enable RLS again with minimal policies
ALTER TABLE public.blood_banks ENABLE ROW LEVEL SECURITY;

-- Step 6: Drop all policies and recreate them with explicit conditions
DO $$
BEGIN
    -- Drop all existing policies to start fresh
    DROP POLICY IF EXISTS "Anyone can view blood banks" ON public.blood_banks;
    DROP POLICY IF EXISTS "Anyone can create blood banks" ON public.blood_banks;
    DROP POLICY IF EXISTS "Users can update their own blood banks" ON public.blood_banks;
    DROP POLICY IF EXISTS "Users can delete their own blood banks" ON public.blood_banks;
    DROP POLICY IF EXISTS "Users can manage their own blood banks" ON public.blood_banks;
    DROP POLICY IF EXISTS "Allow authenticated users to create blood banks" ON public.blood_banks;
    DROP POLICY IF EXISTS "service_role_all_access" ON public.blood_banks;
    DROP POLICY IF EXISTS "public_select_access" ON public.blood_banks;
    DROP POLICY IF EXISTS "auth_insert_access" ON public.blood_banks;
    DROP POLICY IF EXISTS "owner_update_access" ON public.blood_banks;
    DROP POLICY IF EXISTS "owner_delete_access" ON public.blood_banks;
    DROP POLICY IF EXISTS "null_user_id_update_access" ON public.blood_banks;
END $$;

-- Create minimal SELECT policy
CREATE POLICY blood_banks_select_policy 
ON public.blood_banks
FOR SELECT 
TO authenticated
USING (true);

-- Create minimal INSERT policy
CREATE POLICY blood_banks_insert_policy
ON public.blood_banks
FOR INSERT
TO authenticated
WITH CHECK (true);

-- Create minimal UPDATE policy (users can only modify their own)
CREATE POLICY blood_banks_update_policy
ON public.blood_banks
FOR UPDATE
TO authenticated
USING (user_id = auth.uid() OR user_id IS NULL);

-- Create minimal DELETE policy (users can only delete their own)
CREATE POLICY blood_banks_delete_policy
ON public.blood_banks
FOR DELETE
TO authenticated
USING (user_id = auth.uid());

-- Ensure blood_inventory RLS is also configured correctly
ALTER TABLE public.blood_inventory DISABLE ROW LEVEL SECURITY;

-- Reset policies
DO $$
BEGIN
    DROP POLICY IF EXISTS "Anyone can view blood inventory" ON public.blood_inventory;
    DROP POLICY IF EXISTS "Users can manage their blood bank inventory" ON public.blood_inventory;
    DROP POLICY IF EXISTS "Blood bank owners can manage inventory" ON public.blood_inventory;
END $$;

-- Re-enable RLS
ALTER TABLE public.blood_inventory ENABLE ROW LEVEL SECURITY;

-- Create view policy
CREATE POLICY blood_inventory_select_policy
ON public.blood_inventory 
FOR SELECT 
TO authenticated 
USING (true);

-- Create insert/update/delete policy
CREATE POLICY blood_inventory_crud_policy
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
); 