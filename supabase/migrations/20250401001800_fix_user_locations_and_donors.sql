-- Fix relationships between user_locations and donors tables
-- Ensure both tables are compatible with each other

-- First, ensure both tables have all required columns
DO $$
BEGIN
    -- Add latitude, longitude to donors table if they don't exist
    IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_name = 'donors' AND column_name = 'latitude') THEN
        ALTER TABLE donors ADD COLUMN latitude DOUBLE PRECISION;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_name = 'donors' AND column_name = 'longitude') THEN
        ALTER TABLE donors ADD COLUMN longitude DOUBLE PRECISION;
    END IF;

    -- Ensure correct indices exist on both tables
    IF NOT EXISTS (SELECT 1 FROM pg_indexes WHERE tablename = 'donors' AND indexname = 'donors_location_idx') AND
       EXISTS (SELECT 1 FROM information_schema.columns WHERE table_name = 'donors' AND column_name = 'latitude') AND
       EXISTS (SELECT 1 FROM information_schema.columns WHERE table_name = 'donors' AND column_name = 'longitude') THEN
        CREATE INDEX donors_location_idx ON donors USING gist (
            ST_SetSRID(ST_MakePoint(longitude, latitude), 4326)
        );
    END IF;
    
    -- Add last_updated to donors if it doesn't exist
    IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_name = 'donors' AND column_name = 'last_updated') THEN
        ALTER TABLE donors ADD COLUMN last_updated TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now());
    END IF;
    
    -- Ensure triggers to update last_updated exist
    IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'update_donors_last_updated') THEN
        CREATE TRIGGER update_donors_last_updated
        BEFORE UPDATE ON donors
        FOR EACH ROW
        EXECUTE FUNCTION update_updated_at_column();
    END IF;
END $$;

-- Create a function to synchronize donor and user_location data
CREATE OR REPLACE FUNCTION sync_donor_and_location()
RETURNS TRIGGER AS $$
BEGIN
    IF TG_OP = 'INSERT' OR TG_OP = 'UPDATE' THEN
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
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- Create trigger for user_locations
DROP TRIGGER IF EXISTS sync_location_to_donor ON user_locations;
CREATE TRIGGER sync_location_to_donor
AFTER INSERT OR UPDATE ON user_locations
FOR EACH ROW
EXECUTE FUNCTION sync_donor_and_location();

-- Create a function to sync donor to user_location
CREATE OR REPLACE FUNCTION sync_donor_to_location()
RETURNS TRIGGER AS $$
BEGIN
    IF TG_OP = 'INSERT' OR TG_OP = 'UPDATE' THEN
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
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- Create trigger for donors
DROP TRIGGER IF EXISTS sync_donor_to_location ON donors;
CREATE TRIGGER sync_donor_to_location
AFTER INSERT OR UPDATE ON donors
FOR EACH ROW
WHEN (NEW.latitude IS NOT NULL AND NEW.longitude IS NOT NULL)
EXECUTE FUNCTION sync_donor_to_location(); 