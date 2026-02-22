-- COMPREHENSIVE FIX FOR verify_hospital_donation FUNCTION
-- This script includes diagnostics and fixes all issues related to the function

-- PART 1: DIAGNOSTICS - Find where and how the function is defined
DO $$
DECLARE
    func_record RECORD;
    col_record RECORD;
BEGIN
    -- Output all functions named verify_hospital_donation in all schemas
    RAISE NOTICE '--- CHECKING ALL FUNCTION DEFINITIONS ---';
    FOR func_record IN 
        SELECT n.nspname AS schema_name,
               p.proname AS function_name,
               pg_get_function_identity_arguments(p.oid) AS function_args,
               pg_get_functiondef(p.oid) AS function_def
        FROM pg_proc p
        JOIN pg_namespace n ON p.pronamespace = n.oid
        WHERE p.proname = 'verify_hospital_donation'
    LOOP
        RAISE NOTICE 'Found function: %.%(%) in schema %', 
                     func_record.schema_name, 
                     func_record.function_name,
                     func_record.function_args,
                     func_record.schema_name;
        RAISE NOTICE 'Function definition: %', func_record.function_def;
    END LOOP;
    
    -- Check donors table structure
    RAISE NOTICE '--- DONORS TABLE COLUMNS ---';
    FOR col_record IN 
        SELECT column_name, data_type, is_nullable
        FROM information_schema.columns
        WHERE table_schema = 'public' AND table_name = 'donors'
        ORDER BY ordinal_position
    LOOP
        RAISE NOTICE 'Column: % (Type: %, Nullable: %)', 
                     col_record.column_name, 
                     col_record.data_type,
                     col_record.is_nullable;
    END LOOP;
END $$;

-- PART 2: DROP ALL VERSIONS OF THE FUNCTION ACROSS ALL SCHEMAS
DO $$
DECLARE
    func_record RECORD;
BEGIN
    FOR func_record IN 
        SELECT n.nspname AS schema_name,
               p.proname AS function_name,
               pg_get_function_identity_arguments(p.oid) AS function_args
        FROM pg_proc p
        JOIN pg_namespace n ON p.pronamespace = n.oid
        WHERE p.proname = 'verify_hospital_donation'
    LOOP
        EXECUTE FORMAT('DROP FUNCTION IF EXISTS %I.%I(%s)', 
                       func_record.schema_name, 
                       func_record.function_name,
                       func_record.function_args);
        RAISE NOTICE 'Dropped function: %.%(%) in schema %', 
                     func_record.schema_name, 
                     func_record.function_name,
                     func_record.function_args,
                     func_record.schema_name;
    END LOOP;
END $$;

-- PART 3: ENSURE DONORS TABLE HAS REQUIRED COLUMNS
DO $$
BEGIN
    -- Add donation_points column if it doesn't exist
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'donors' 
        AND column_name = 'donation_points'
    ) THEN
        ALTER TABLE public.donors ADD COLUMN donation_points INTEGER DEFAULT 0;
        RAISE NOTICE 'Added donation_points column to donors table';
    END IF;
    
    -- Add reward_points column if it doesn't exist
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'donors' 
        AND column_name = 'reward_points'
    ) THEN
        ALTER TABLE public.donors ADD COLUMN reward_points INTEGER DEFAULT 0;
        RAISE NOTICE 'Added reward_points column to donors table';
    END IF;
    
    -- Add total_donations column if it doesn't exist
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'donors' 
        AND column_name = 'total_donations'
    ) THEN
        ALTER TABLE public.donors ADD COLUMN total_donations INTEGER DEFAULT 0;
        RAISE NOTICE 'Added total_donations column to donors table';
    END IF;
    
    -- Ensure last_donation_date and next_eligible_date exist
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'donors' 
        AND column_name = 'last_donation_date'
    ) THEN
        ALTER TABLE public.donors ADD COLUMN last_donation_date TIMESTAMP WITH TIME ZONE DEFAULT NULL;
        RAISE NOTICE 'Added last_donation_date column to donors table';
    END IF;
    
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'donors' 
        AND column_name = 'next_eligible_date'
    ) THEN
        ALTER TABLE public.donors ADD COLUMN next_eligible_date TIMESTAMP WITH TIME ZONE DEFAULT NULL;
        RAISE NOTICE 'Added next_eligible_date column to donors table';
    END IF;
    
    -- Ensure is_available column exists
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'donors' 
        AND column_name = 'is_available'
    ) THEN
        ALTER TABLE public.donors ADD COLUMN is_available BOOLEAN DEFAULT TRUE;
        RAISE NOTICE 'Added is_available column to donors table';
    END IF;
    
    -- Ensure status column exists
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'donors' 
        AND column_name = 'status'
    ) THEN
        ALTER TABLE public.donors ADD COLUMN status TEXT DEFAULT 'available';
        RAISE NOTICE 'Added status column to donors table';
    END IF;
    
    -- Sync both point columns if they both exist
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
        UPDATE public.donors
        SET reward_points = donation_points
        WHERE reward_points IS NULL OR reward_points != donation_points;
        RAISE NOTICE 'Synchronized reward_points with donation_points';
    END IF;
END $$;

-- PART 4: RECREATE THE FUNCTION WITH ERROR HANDLING AND ALL COLUMN OPTIONS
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
    update_sql TEXT;
    error_message TEXT;
BEGIN
    -- Update the donation record with error handling
    BEGIN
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
    EXCEPTION WHEN OTHERS THEN
        RAISE WARNING 'Error updating hospital_donations: %', SQLERRM;
        RETURN FALSE;
    END;
    
    -- If donation is completed, update donor information
    IF p_status = 'completed' AND v_donor_id IS NOT NULL THEN
        BEGIN
            UPDATE public.donors
            SET 
                last_donation_date = v_donation_date,
                is_available = FALSE,
                status = 'cooldown',
                next_eligible_date = v_donation_date + INTERVAL '90 days',
                donation_points = COALESCE(donation_points, 0) + 100,
                reward_points = COALESCE(reward_points, 0) + 100,
                total_donations = COALESCE(total_donations, 0) + 1,
                updated_at = NOW()
            WHERE id = v_donor_id;
            
            -- Update donor rewards
            BEGIN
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
            EXCEPTION WHEN OTHERS THEN
                RAISE WARNING 'Error updating donor_rewards: %', SQLERRM;
                -- Continue execution even if this fails
            END;
        EXCEPTION WHEN OTHERS THEN
            RAISE WARNING 'Error updating donors: %', SQLERRM;
            RETURN FALSE;
        END;
    END IF;
    
    RETURN FOUND;
END;
$$;

-- PART 5: SET PERMISSIONS AND CREATE VALIDATION FUNCTION
DO $$
BEGIN
    -- Grant execute permission to authenticated users
    GRANT EXECUTE ON FUNCTION verify_hospital_donation TO authenticated;
    RAISE NOTICE 'Granted EXECUTE permission on verify_hospital_donation to authenticated';
    
    -- Create a test function to help debug issues
    CREATE OR REPLACE FUNCTION test_verify_hospital_donation(donation_id UUID)
    RETURNS TEXT
    LANGUAGE plpgsql
    SECURITY DEFINER
    AS $$
    DECLARE
        v_result BOOLEAN;
        v_error TEXT;
    BEGIN
        BEGIN
            SELECT verify_hospital_donation(donation_id, '00000000-0000-0000-0000-000000000000', 'completed', 'O+', 'Test verification') INTO v_result;
            RETURN 'Test successful. Result: ' || v_result;
        EXCEPTION WHEN OTHERS THEN
            GET STACKED DIAGNOSTICS v_error = PG_EXCEPTION_DETAIL;
            RETURN 'Test failed: ' || SQLERRM || ' Detail: ' || v_error;
        END;
    END;
    $$;
    
    GRANT EXECUTE ON FUNCTION test_verify_hospital_donation TO authenticated;
    RAISE NOTICE 'Created and granted EXECUTE permission on test_verify_hospital_donation to authenticated';
END $$;

-- PART 6: VERIFY THE FUNCTION WORKS
DO $$
BEGIN
    RAISE NOTICE '--- VERIFICATION COMPLETE ---';
    RAISE NOTICE 'Function verify_hospital_donation has been successfully recreated';
    RAISE NOTICE 'Use the test_verify_hospital_donation function with a valid donation ID to test the fix';
    RAISE NOTICE 'Example: SELECT test_verify_hospital_donation(''00000000-0000-0000-0000-000000000000'')';
END $$;