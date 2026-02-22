-- Fix infinite recursion in the donor and user_locations synchronization triggers
-- The current triggers cause stack overflow when inserting into donors table

-- Drop existing triggers first
DROP TRIGGER IF EXISTS sync_location_to_donor ON user_locations;
DROP TRIGGER IF EXISTS sync_donor_to_location ON donors;

-- Create a modified function to synchronize from user_location to donor with recursion prevention
CREATE OR REPLACE FUNCTION sync_location_to_donor_safe()
RETURNS TRIGGER AS $$
BEGIN
    -- Set a session variable to prevent recursive triggering
    IF current_setting('app.sync_in_progress', TRUE) = 'true' THEN
        -- Skip this trigger if synchronization is already in progress
        RETURN NEW;
    END IF;
    
    -- Set the session variable to indicate sync in progress
    PERFORM set_config('app.sync_in_progress', 'true', TRUE);
    
    -- If user_locations is updated, update donors if it exists
    IF EXISTS (SELECT 1 FROM donors WHERE user_id = NEW.user_id) THEN
        UPDATE donors
        SET 
            blood_type = NEW.blood_type,
            latitude = NEW.latitude,
            longitude = NEW.longitude,
            is_available = NEW.is_available,
            updated_at = now()
        WHERE user_id = NEW.user_id;
    END IF;
    
    -- Reset the session variable after synchronization
    PERFORM set_config('app.sync_in_progress', 'false', TRUE);
    
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- Create a modified function to sync from donor to user_location with recursion prevention
CREATE OR REPLACE FUNCTION sync_donor_to_location_safe()
RETURNS TRIGGER AS $$
BEGIN
    -- Check if synchronization is already in progress
    IF current_setting('app.sync_in_progress', TRUE) = 'true' THEN
        -- Skip this trigger if synchronization is already in progress
        RETURN NEW;
    END IF;
    
    -- Set the session variable to indicate sync in progress
    PERFORM set_config('app.sync_in_progress', 'true', TRUE);
    
    -- If donor is updated, update or insert into user_locations
    INSERT INTO user_locations (user_id, blood_type, latitude, longitude, is_available)
    VALUES (
        NEW.user_id,
        NEW.blood_type,
        NEW.latitude,
        NEW.longitude,
        NEW.is_available
    )
    ON CONFLICT (user_id) 
    DO UPDATE SET
        blood_type = NEW.blood_type,
        latitude = NEW.latitude,
        longitude = NEW.longitude,
        is_available = NEW.is_available,
        last_updated = now();
    
    -- Reset the session variable after synchronization
    PERFORM set_config('app.sync_in_progress', 'false', TRUE);
    
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- Recreate the triggers with the new safe functions
CREATE TRIGGER sync_location_to_donor
AFTER INSERT OR UPDATE ON user_locations
FOR EACH ROW
EXECUTE FUNCTION sync_location_to_donor_safe();

CREATE TRIGGER sync_donor_to_location
AFTER INSERT OR UPDATE ON donors
FOR EACH ROW
WHEN (NEW.latitude IS NOT NULL AND NEW.longitude IS NOT NULL)
EXECUTE FUNCTION sync_donor_to_location_safe();

-- Create a helper function to initialize or reinitialize the session variable
CREATE OR REPLACE FUNCTION init_sync_variable()
RETURNS VOID AS $$
BEGIN
    PERFORM set_config('app.sync_in_progress', 'false', TRUE);
END;
$$ LANGUAGE plpgsql;

-- Execute the helper function to initialize the variable
SELECT init_sync_variable();

-- Make sure both functions have execute permissions for authenticated users
GRANT EXECUTE ON FUNCTION sync_location_to_donor_safe() TO authenticated;
GRANT EXECUTE ON FUNCTION sync_donor_to_location_safe() TO authenticated;
GRANT EXECUTE ON FUNCTION init_sync_variable() TO authenticated; 