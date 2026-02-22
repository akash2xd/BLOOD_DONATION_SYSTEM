-- This migration fixes policy conflicts in other migrations

-- Function to safely drop and recreate policies
CREATE OR REPLACE FUNCTION fix_policy(
    p_table TEXT,
    p_policy_name TEXT,
    p_operation TEXT, -- SELECT, INSERT, UPDATE, DELETE, ALL
    p_role TEXT, -- authenticated, anon, etc.
    p_using TEXT, -- USING clause
    p_with_check TEXT DEFAULT NULL -- WITH CHECK clause
) RETURNS VOID AS $$
DECLARE
    policy_exists BOOLEAN;
    sql_command TEXT;
BEGIN
    -- Check if policy exists
    SELECT EXISTS (
        SELECT 1 FROM pg_policies
        WHERE tablename = p_table
        AND policyname = p_policy_name
    ) INTO policy_exists;
    
    -- Drop policy if it exists
    IF policy_exists THEN
        EXECUTE format('DROP POLICY IF EXISTS %I ON %I', p_policy_name, p_table);
    END IF;
    
    -- Create policy with special handling for INSERT operations
    IF p_operation = 'INSERT' THEN
        -- For INSERT, omit the USING clause and only use WITH CHECK
        sql_command := format('CREATE POLICY %I ON %I FOR %s TO %s', 
            p_policy_name, p_table, p_operation, p_role);
        
        -- Add WITH CHECK (required for INSERT)
        IF p_with_check IS NOT NULL THEN
            sql_command := sql_command || format(' WITH CHECK (%s)', p_with_check);
        ELSE
            -- Default to true if no WITH CHECK provided for INSERT
            sql_command := sql_command || ' WITH CHECK (true)';
        END IF;
    ELSE
        -- For other operations, use standard format
        sql_command := format('CREATE POLICY %I ON %I FOR %s TO %s USING (%s)', 
            p_policy_name, p_table, p_operation, p_role, p_using);
        
        -- Add WITH CHECK if provided and not INSERT operation
        IF p_with_check IS NOT NULL THEN
            sql_command := sql_command || format(' WITH CHECK (%s)', p_with_check);
        END IF;
    END IF;
    
    -- Execute the command
    EXECUTE sql_command;
END;
$$ LANGUAGE plpgsql;

-- Fix emergency_requests policies
SELECT fix_policy(
    'emergency_requests',
    'Users can update their own emergency requests',
    'UPDATE',
    'authenticated',
    'auth.uid() = user_id'
);

SELECT fix_policy(
    'emergency_requests',
    'Anyone can create emergency requests',
    'INSERT',
    'authenticated',
    NULL,
    'auth.uid() = user_id'
);

SELECT fix_policy(
    'emergency_requests',
    'Anyone can view emergency requests',
    'SELECT',
    'authenticated',
    'true'
);

-- Fix donor_responses policies
SELECT fix_policy(
    'donor_responses',
    'Donors can update their own responses',
    'UPDATE',
    'authenticated',
    'EXISTS (SELECT 1 FROM donors WHERE donors.id = donor_responses.donor_id AND donors.user_id = auth.uid())'
);

SELECT fix_policy(
    'donor_responses',
    'Donors can insert their own responses',
    'INSERT',
    'authenticated',
    NULL,
    'EXISTS (SELECT 1 FROM donors WHERE donors.id = donor_responses.donor_id AND donors.user_id = auth.uid())'
);

SELECT fix_policy(
    'donor_responses',
    'Anyone can view donor responses',
    'SELECT',
    'authenticated',
    'true'
);

-- Fix user_locations policies
SELECT fix_policy(
    'user_locations',
    'Users can view all locations',
    'SELECT',
    'authenticated',
    'true'
);

SELECT fix_policy(
    'user_locations',
    'Users can update their own location',
    'UPDATE',
    'authenticated',
    'auth.uid() = user_id',
    'auth.uid() = user_id'
);

SELECT fix_policy(
    'user_locations',
    'Users can insert their own location',
    'INSERT',
    'authenticated',
    NULL,
    'auth.uid() = user_id'
);

-- Fix notifications policies
SELECT fix_policy(
    'notifications',
    'Users can see their own notifications',
    'SELECT',
    'authenticated',
    'auth.uid() = user_id'
);

SELECT fix_policy(
    'notifications',
    'Users can update their own notifications',
    'UPDATE',
    'authenticated',
    'auth.uid() = user_id'
);

SELECT fix_policy(
    'notifications',
    'System can create notifications',
    'INSERT',
    'authenticated',
    NULL,
    'true'
);

-- Fix profiles policies
SELECT fix_policy(
    'profiles',
    'Users can view all profiles',
    'SELECT',
    'authenticated',
    'true'
);

SELECT fix_policy(
    'profiles',
    'Users can update their own profile',
    'UPDATE',
    'authenticated',
    'auth.uid() = id',
    'auth.uid() = id'
);

SELECT fix_policy(
    'profiles',
    'Users can insert their own profile',
    'INSERT',
    'authenticated',
    NULL,
    'auth.uid() = id'
); 