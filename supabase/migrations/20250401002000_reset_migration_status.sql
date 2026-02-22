-- This migration is designed to reset the migration status if there are issues
-- It will allow re-running migrations if needed

-- Function to check if a relation exists
CREATE OR REPLACE FUNCTION check_relation_exists(schema_name text, relation_name text)
RETURNS boolean AS $$
BEGIN
    RETURN EXISTS (
        SELECT 1
        FROM pg_catalog.pg_class c
        JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
        WHERE n.nspname = schema_name
        AND c.relname = relation_name
    );
END;
$$ LANGUAGE plpgsql;

-- Function to check if a column exists in a relation
CREATE OR REPLACE FUNCTION check_column_exists(schema_name text, relation_name text, column_name text)
RETURNS boolean AS $$
BEGIN
    RETURN EXISTS (
        SELECT 1
        FROM information_schema.columns
        WHERE table_schema = schema_name
        AND table_name = relation_name
        AND column_name = column_name
    );
END;
$$ LANGUAGE plpgsql;

-- Try to clean up any incomplete migrations or data issues
DO $$
BEGIN
    -- Make sure schema_migrations table exists
    IF NOT EXISTS (SELECT 1 FROM information_schema.tables 
                  WHERE table_schema = 'supabase_migrations' 
                  AND table_name = 'schema_migrations') THEN
        -- Create schema and table if they don't exist
        CREATE SCHEMA IF NOT EXISTS supabase_migrations;
        
        CREATE TABLE IF NOT EXISTS supabase_migrations.schema_migrations (
            version text PRIMARY KEY,
            statements text[],
            name text
        );
    END IF;
    
    -- Ensure user_locations has the correct structure
    IF EXISTS (SELECT 1 FROM information_schema.tables 
              WHERE table_schema = 'public' 
              AND table_name = 'user_locations') THEN
              
        -- Add user_id if it doesn't exist
        IF NOT EXISTS (SELECT 1 FROM information_schema.columns 
                      WHERE table_schema = 'public' 
                      AND table_name = 'user_locations' 
                      AND column_name = 'user_id') THEN
            ALTER TABLE public.user_locations ADD COLUMN user_id UUID REFERENCES auth.users(id);
        END IF;
        
        -- Make sure user_id is NOT NULL
        ALTER TABLE public.user_locations 
        ALTER COLUMN user_id SET NOT NULL;
        
        -- Delete any rows with NULL user_id (shouldn't be any, but just in case)
        DELETE FROM public.user_locations WHERE user_id IS NULL;
        
        -- Make sure foreign key constraint exists
        IF NOT EXISTS (
            SELECT 1 FROM information_schema.table_constraints tc
            JOIN information_schema.key_column_usage kcu
            ON tc.constraint_name = kcu.constraint_name
            WHERE tc.constraint_type = 'FOREIGN KEY'
            AND tc.table_schema = 'public'
            AND tc.table_name = 'user_locations'
            AND kcu.column_name = 'user_id'
        ) THEN
            ALTER TABLE public.user_locations
            ADD CONSTRAINT user_locations_user_id_fkey
            FOREIGN KEY (user_id) REFERENCES auth.users(id);
        END IF;
    END IF;
    
    -- Clean up any test data migrations to avoid issues
    IF EXISTS (SELECT 1 FROM supabase_migrations.schema_migrations 
              WHERE version = '20240317000009') THEN
        DELETE FROM supabase_migrations.schema_migrations 
        WHERE version = '20240317000009';
    END IF;
END $$; 