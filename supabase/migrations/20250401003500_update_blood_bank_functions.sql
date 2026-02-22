-- Update blood bank related functions to work with the new column names

-- Create a view to make UI compatibility easier
CREATE OR REPLACE VIEW public.blood_inventory_view AS
SELECT
    bi.id,
    bi.blood_bank_id,
    bi.blood_type,
    bi.units_available as quantity,
    bi.units_available,
    bi.last_updated,
    bi.created_at,
    bi.updated_at,
    bb.name as blood_bank_name,
    bb.address as blood_bank_address,
    bb.latitude,
    bb.longitude,
    bb.status
FROM
    public.blood_inventory bi
JOIN
    public.blood_banks bb ON bi.blood_bank_id = bb.id;

-- Update trigger to ensure updated_at is updated
CREATE OR REPLACE FUNCTION update_blood_inventory_updated_at()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at = NOW();
    NEW.last_updated = NOW();
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- Create the trigger if it doesn't exist
DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_trigger 
        WHERE tgname = 'update_blood_inventory_updated_at_trigger'
    ) THEN
        CREATE TRIGGER update_blood_inventory_updated_at_trigger
        BEFORE UPDATE ON blood_inventory
        FOR EACH ROW
        EXECUTE FUNCTION update_blood_inventory_updated_at();
    END IF;
END $$;

-- Function to update blood inventory level
CREATE OR REPLACE FUNCTION update_blood_inventory(
    p_blood_bank_id UUID,
    p_blood_type TEXT,
    p_units INTEGER
)
RETURNS VOID AS $$
BEGIN
    -- Check if inventory entry exists
    IF EXISTS (
        SELECT 1 FROM blood_inventory 
        WHERE blood_bank_id = p_blood_bank_id 
        AND blood_type = p_blood_type
    ) THEN
        -- Update existing entry
        UPDATE blood_inventory
        SET units_available = 
            CASE 
                WHEN units_available + p_units < 0 THEN 0
                ELSE units_available + p_units
            END,
            last_updated = NOW()
        WHERE blood_bank_id = p_blood_bank_id 
        AND blood_type = p_blood_type;
    ELSE
        -- Create new entry with positive units only
        INSERT INTO blood_inventory (
            blood_bank_id,
            blood_type,
            units_available,
            last_updated
        ) VALUES (
            p_blood_bank_id,
            p_blood_type,
            GREATEST(p_units, 0),
            NOW()
        );
    END IF;
END;
$$ LANGUAGE plpgsql;

-- Function to check blood availability
CREATE OR REPLACE FUNCTION check_blood_availability(
    p_blood_type TEXT,
    p_latitude DOUBLE PRECISION,
    p_longitude DOUBLE PRECISION,
    p_radius_km DOUBLE PRECISION DEFAULT 50
)
RETURNS TABLE (
    blood_bank_id UUID,
    blood_bank_name TEXT,
    distance_km DOUBLE PRECISION,
    units_available INTEGER,
    address TEXT,
    phone TEXT,
    latitude DOUBLE PRECISION,
    longitude DOUBLE PRECISION
) AS $$
BEGIN
    RETURN QUERY
    SELECT
        bb.id as blood_bank_id,
        bb.name as blood_bank_name,
        (
            6371 * acos(
                cos(radians(p_latitude)) * cos(radians(bb.latitude)) *
                cos(radians(bb.longitude) - radians(p_longitude)) +
                sin(radians(p_latitude)) * sin(radians(bb.latitude))
            )
        ) as distance_km,
        bi.units_available,
        bb.address,
        bb.phone,
        bb.latitude,
        bb.longitude
    FROM
        blood_banks bb
    JOIN
        blood_inventory bi ON bb.id = bi.blood_bank_id
    WHERE
        bi.blood_type = p_blood_type
        AND bi.units_available > 0
        AND bb.status = 'active'
        AND (
            6371 * acos(
                cos(radians(p_latitude)) * cos(radians(bb.latitude)) *
                cos(radians(bb.longitude) - radians(p_longitude)) +
                sin(radians(p_latitude)) * sin(radians(bb.latitude))
            )
        ) <= p_radius_km
    ORDER BY
        distance_km ASC,
        bi.units_available DESC;
END;
$$ LANGUAGE plpgsql;

-- Function to get blood bank summary
CREATE OR REPLACE FUNCTION get_blood_bank_summary(
    p_blood_bank_id UUID
)
RETURNS JSON AS $$
DECLARE
    result JSON;
BEGIN
    SELECT json_build_object(
        'blood_bank_id', bb.id,
        'name', bb.name,
        'address', bb.address,
        'phone', bb.phone,
        'email', bb.email,
        'website', bb.website,
        'operating_hours', bb.operating_hours,
        'is_verified', bb.is_verified,
        'status', bb.status,
        'inventory', (
            SELECT json_object_agg(bi.blood_type, bi.units_available)
            FROM blood_inventory bi
            WHERE bi.blood_bank_id = bb.id
        )
    ) INTO result
    FROM blood_banks bb
    WHERE bb.id = p_blood_bank_id;

    RETURN result;
END;
$$ LANGUAGE plpgsql; 