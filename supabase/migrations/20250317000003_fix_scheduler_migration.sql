-- Fix scheduler migration by inserting it into schema_migrations
DO $$
BEGIN
    -- First, try to delete any existing record for this migration
    DELETE FROM supabase_migrations.schema_migrations WHERE version = '20250317000000';
    
    -- Then insert the migration record
    INSERT INTO supabase_migrations.schema_migrations (version, name, statements)
    VALUES (
        '20250317000000',
        'add_scheduler_tables',
        ARRAY['CREATE TABLE IF NOT EXISTS public.scheduled_donations (...); -- Tables already exist']
    );
    
    -- Delete the temporary migration we created earlier
    DELETE FROM supabase_migrations.schema_migrations WHERE version = '20250317000001';
EXCEPTION
    WHEN undefined_table THEN
        -- If schema_migrations doesn't exist, create it first
        CREATE SCHEMA IF NOT EXISTS supabase_migrations;
        CREATE TABLE IF NOT EXISTS supabase_migrations.schema_migrations (
            version text PRIMARY KEY,
            statements text[],
            name text
        );
        
        -- Then try the insert again
        INSERT INTO supabase_migrations.schema_migrations (version, name, statements)
        VALUES (
            '20250317000000',
            'add_scheduler_tables',
            ARRAY['CREATE TABLE IF NOT EXISTS public.scheduled_donations (...); -- Tables already exist']
        );
END $$; 