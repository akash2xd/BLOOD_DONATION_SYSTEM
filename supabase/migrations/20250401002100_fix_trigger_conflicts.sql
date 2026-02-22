-- This migration fixes any trigger conflicts in other migrations

-- Fix trigger conflicts by recreating them correctly
DO $$
DECLARE
    trigger_record RECORD;
    trigger_name TEXT;
    tables_to_check TEXT[] := ARRAY['donors', 'emergency_requests', 'request_notifications', 'user_locations', 'profiles', 'blood_banks', 'blood_inventory', 'realtime_locations', 'notifications', 'chat_messages', 'chatbot_interactions'];
    current_table TEXT;
    trigger_exists BOOLEAN;
BEGIN
    -- Loop through all tables that might have update triggers
    FOREACH current_table IN ARRAY tables_to_check
    LOOP
        -- Check if table exists
        IF EXISTS (SELECT 1 FROM information_schema.tables WHERE table_name = current_table AND table_schema = 'public') THEN
            -- Normal updated_at trigger name
            trigger_name := 'update_' || current_table || '_updated_at';
            
            -- Check if trigger exists
            SELECT EXISTS (
                SELECT 1 FROM pg_trigger
                WHERE tgname = trigger_name
            ) INTO trigger_exists;
            
            -- If trigger doesn't exist but table has updated_at column, create it
            IF NOT trigger_exists AND EXISTS (
                SELECT 1 FROM information_schema.columns
                WHERE table_name = current_table
                AND column_name = 'updated_at'
                AND table_schema = 'public'
            ) THEN
                EXECUTE format('
                    CREATE TRIGGER %I
                    BEFORE UPDATE ON %I
                    FOR EACH ROW
                    EXECUTE FUNCTION update_updated_at_column()', 
                    trigger_name, current_table
                );
            END IF;
            
            -- Check for the modtime variant
            trigger_name := 'update_' || current_table || '_modtime';
            
            -- Check if trigger exists
            SELECT EXISTS (
                SELECT 1 FROM pg_trigger
                WHERE tgname = trigger_name
            ) INTO trigger_exists;
            
            -- If trigger doesn't exist but table has updated_at column, create it
            IF NOT trigger_exists AND EXISTS (
                SELECT 1 FROM information_schema.columns
                WHERE table_name = current_table
                AND column_name = 'updated_at'
                AND table_schema = 'public'
            ) THEN
                EXECUTE format('
                    CREATE TRIGGER %I
                    BEFORE UPDATE ON %I
                    FOR EACH ROW
                    EXECUTE FUNCTION update_modified_column()', 
                    trigger_name, current_table
                );
            END IF;
        END IF;
    END LOOP;
END $$;

-- Ensure both update functions exist
CREATE OR REPLACE FUNCTION update_updated_at_column()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at = now();
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION update_modified_column()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at = now();
    RETURN NEW;
END;
$$ LANGUAGE plpgsql; 