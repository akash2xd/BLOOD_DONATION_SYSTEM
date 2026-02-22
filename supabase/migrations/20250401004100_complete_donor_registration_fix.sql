-- This migration provides a complete fix for donor registration issues
-- Addresses both the stack depth exceeded error and PostGIS compatibility issues

-- First, ensure proper columns exist in the donors table and fix indices
DO $$
BEGIN
    -- First check if donors table exists
    IF NOT EXISTS (SELECT 1 FROM information_schema.tables WHERE table_name = 'donors') THEN
        RAISE NOTICE 'donors table does not exist, skipping column check';
        RETURN;
    END IF;

    -- Check for latitude/longitude columns
    IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_name = 'donors' AND column_name = 'latitude') THEN
        ALTER TABLE donors ADD COLUMN latitude DOUBLE PRECISION;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_name = 'donors' AND column_name = 'longitude') THEN
        ALTER TABLE donors ADD COLUMN longitude DOUBLE PRECISION;
    END IF;

    -- Check for is_available column
    IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_name = 'donors' AND column_name = 'is_available') THEN
        ALTER TABLE donors ADD COLUMN is_available BOOLEAN DEFAULT true;
    END IF;

    -- Check for response_rate column
    IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_name = 'donors' AND column_name = 'response_rate') THEN
        ALTER TABLE donors ADD COLUMN response_rate INTEGER DEFAULT 100;
    END IF;

    -- Ensure proper indices exist (if PostGIS is available)
    BEGIN
        -- Try to create a PostGIS index if PostGIS is available
        IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'postgis') AND 
           NOT EXISTS (SELECT 1 FROM pg_indexes WHERE tablename = 'donors' AND indexname = 'donors_location_idx') THEN
            CREATE INDEX donors_location_idx ON donors USING gist (
                ST_SetSRID(ST_MakePoint(longitude, latitude), 4326)
            );
        END IF;
    EXCEPTION WHEN OTHERS THEN
        -- If PostGIS is not available, create simple indices on lat/long
        IF NOT EXISTS (SELECT 1 FROM pg_indexes WHERE tablename = 'donors' AND indexname = 'donors_lat_idx') THEN
            CREATE INDEX donors_lat_idx ON donors (latitude);
        END IF;
        
        IF NOT EXISTS (SELECT 1 FROM pg_indexes WHERE tablename = 'donors' AND indexname = 'donors_long_idx') THEN
            CREATE INDEX donors_long_idx ON donors (longitude);
        END IF;
    END;
END $$;

-- Create a location-independent function for finding donors without using PostGIS
-- This will work even if PostGIS extension is not available
CREATE OR REPLACE FUNCTION find_donors_by_location(
    p_blood_type TEXT,
    p_latitude DOUBLE PRECISION,
    p_longitude DOUBLE PRECISION,
    p_radius_km DOUBLE PRECISION DEFAULT 10
)
RETURNS TABLE (
    donor_id UUID,
    user_id UUID,
    first_name TEXT,
    last_name TEXT,
    blood_type TEXT,
    latitude DOUBLE PRECISION,
    longitude DOUBLE PRECISION,
    distance_km DOUBLE PRECISION
) AS $$
BEGIN
    -- Check if PostGIS is available
    IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'postgis') THEN
        -- Use PostGIS for accurate distance calculation
        RETURN QUERY
        SELECT 
            d.id AS donor_id,
            d.user_id,
            d.first_name,
            d.last_name,
            d.blood_type,
            d.latitude,
            d.longitude,
            ST_DistanceSphere(
                ST_SetSRID(ST_MakePoint(d.longitude, d.latitude), 4326),
                ST_SetSRID(ST_MakePoint(p_longitude, p_latitude), 4326)
            ) / 1000 AS distance_km
        FROM donors d
        WHERE 
            d.is_available = true AND
            d.blood_type = p_blood_type AND
            d.latitude IS NOT NULL AND
            d.longitude IS NOT NULL AND
            ST_DistanceSphere(
                ST_SetSRID(ST_MakePoint(d.longitude, d.latitude), 4326),
                ST_SetSRID(ST_MakePoint(p_longitude, p_latitude), 4326)
            ) / 1000 <= p_radius_km
        ORDER BY distance_km;
    ELSE
        -- Use Haversine formula as a fallback without PostGIS
        RETURN QUERY
        SELECT
            d.id AS donor_id,
            d.user_id,
            d.first_name,
            d.last_name,
            d.blood_type,
            d.latitude,
            d.longitude,
            -- Haversine formula to calculate distance in kilometers
            (
                6371 * acos(
                    cos(radians(p_latitude)) * cos(radians(d.latitude)) *
                    cos(radians(d.longitude) - radians(p_longitude)) +
                    sin(radians(p_latitude)) * sin(radians(d.latitude))
                )
            ) AS distance_km
        FROM donors d
        WHERE
            d.is_available = true AND
            d.blood_type = p_blood_type AND
            d.latitude IS NOT NULL AND
            d.longitude IS NOT NULL
        HAVING
            (
                6371 * acos(
                    cos(radians(p_latitude)) * cos(radians(d.latitude)) *
                    cos(radians(d.longitude) - radians(p_longitude)) +
                    sin(radians(p_latitude)) * sin(radians(d.latitude))
                )
            ) <= p_radius_km
        ORDER BY distance_km;
    END IF;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Modify triggers for donor and user_locations sync to be safer
-- First, we'll drop previous triggers and create safer versions that don't cause stack overflow
DROP TRIGGER IF EXISTS sync_location_to_donor ON user_locations;
DROP TRIGGER IF EXISTS sync_donor_to_location ON donors;
DROP FUNCTION IF EXISTS sync_location_to_donor_safe;
DROP FUNCTION IF EXISTS sync_donor_to_location_safe;

-- Create a variable to track recursion state
DO $$
BEGIN
    EXECUTE 'SET LOCAL app.sync_in_progress = false';
END $$;

-- Create a modified function to synchronize from user_location to donor with recursion prevention
CREATE OR REPLACE FUNCTION sync_location_to_donor_safe()
RETURNS TRIGGER AS $$
DECLARE
    sync_active BOOLEAN;
BEGIN
    -- Get current synchronization state
    BEGIN
        sync_active := current_setting('app.sync_in_progress', TRUE)::BOOLEAN;
    EXCEPTION WHEN OTHERS THEN
        sync_active := FALSE;
    END;
    
    -- Skip this trigger if synchronization is already in progress
    IF sync_active THEN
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
EXCEPTION WHEN OTHERS THEN
    -- Ensure we reset the sync flag even if an error occurs
    PERFORM set_config('app.sync_in_progress', 'false', TRUE);
    RAISE;
END;
$$ LANGUAGE plpgsql;

-- Create a modified function to sync from donor to user_location with recursion prevention
CREATE OR REPLACE FUNCTION sync_donor_to_location_safe()
RETURNS TRIGGER AS $$
DECLARE
    sync_active BOOLEAN;
BEGIN
    -- Get current synchronization state
    BEGIN
        sync_active := current_setting('app.sync_in_progress', TRUE)::BOOLEAN;
    EXCEPTION WHEN OTHERS THEN
        sync_active := FALSE;
    END;
    
    -- Skip this trigger if synchronization is already in progress
    IF sync_active THEN
        RETURN NEW;
    END IF;
    
    -- Set the session variable to indicate sync in progress
    PERFORM set_config('app.sync_in_progress', 'true', TRUE);
    
    -- If donor is updated, update or insert into user_locations
    BEGIN
        -- Check if user_locations table exists
        IF EXISTS (SELECT 1 FROM information_schema.tables WHERE table_name = 'user_locations') THEN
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
        END IF;
    EXCEPTION WHEN OTHERS THEN
        -- Log error but don't fail the entire transaction
        RAISE NOTICE 'Error syncing donor to user_locations: %', SQLERRM;
    END;
    
    -- Reset the session variable after synchronization
    PERFORM set_config('app.sync_in_progress', 'false', TRUE);
    
    RETURN NEW;
EXCEPTION WHEN OTHERS THEN
    -- Ensure we reset the sync flag even if an error occurs
    PERFORM set_config('app.sync_in_progress', 'false', TRUE);
    RAISE;
END;
$$ LANGUAGE plpgsql;

-- Recreate the triggers with better error handling
BEGIN;
-- Check if user_locations table exists before creating trigger
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM information_schema.tables WHERE table_name = 'user_locations') THEN
        EXECUTE '
        CREATE TRIGGER sync_location_to_donor
        AFTER INSERT OR UPDATE ON user_locations
        FOR EACH ROW
        EXECUTE FUNCTION sync_location_to_donor_safe()';
    END IF;
EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'Error creating sync_location_to_donor trigger: %', SQLERRM;
END $$;

-- Create trigger on donors for syncing to user_locations
CREATE TRIGGER sync_donor_to_location
AFTER INSERT OR UPDATE ON donors
FOR EACH ROW
WHEN (NEW.latitude IS NOT NULL AND NEW.longitude IS NOT NULL)
EXECUTE FUNCTION sync_donor_to_location_safe();
COMMIT;

-- Initialize session variable
DO $$
BEGIN
    PERFORM set_config('app.sync_in_progress', 'false', TRUE);
END $$;

-- Grant execute permissions
GRANT EXECUTE ON FUNCTION sync_location_to_donor_safe() TO authenticated;
GRANT EXECUTE ON FUNCTION sync_donor_to_location_safe() TO authenticated;
GRANT EXECUTE ON FUNCTION find_donors_by_location(TEXT, DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION) TO authenticated; 