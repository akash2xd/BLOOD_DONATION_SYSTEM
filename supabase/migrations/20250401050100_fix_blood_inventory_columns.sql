-- Fix blood_inventory table to ensure it has units_available column

-- Check if blood_inventory table has the units_available column
DO $$
DECLARE
    column_exists BOOLEAN;
BEGIN
    -- Check if 'units_available' column exists
    SELECT EXISTS (
        SELECT 1
        FROM information_schema.columns
        WHERE table_schema = 'public'
        AND table_name = 'blood_inventory'
        AND column_name = 'units_available'
    ) INTO column_exists;
    
    IF NOT column_exists THEN
        -- Check if 'quantity' column exists (to rename it)
        SELECT EXISTS (
            SELECT 1
            FROM information_schema.columns
            WHERE table_schema = 'public'
            AND table_name = 'blood_inventory'
            AND column_name = 'quantity'
        ) INTO column_exists;
        
        IF column_exists THEN
            -- Rename quantity to units_available
            ALTER TABLE public.blood_inventory RENAME COLUMN quantity TO units_available;
            RAISE NOTICE 'Renamed quantity column to units_available in blood_inventory table';
        ELSE
            -- Add units_available column if neither exists
            ALTER TABLE public.blood_inventory ADD COLUMN units_available INTEGER NOT NULL DEFAULT 0;
            RAISE NOTICE 'Added units_available column to blood_inventory table';
        END IF;
    END IF;
END $$;

-- Update the find_nearby_blood_banks function to use units_available instead of quantity
CREATE OR REPLACE FUNCTION find_nearby_blood_banks(
    p_latitude DOUBLE PRECISION,
    p_longitude DOUBLE PRECISION,
    p_radius_km DOUBLE PRECISION DEFAULT 10,
    p_blood_type TEXT DEFAULT NULL
)
RETURNS TABLE (
    bank_id UUID,
    name TEXT,
    address TEXT,
    phone TEXT,
    latitude DOUBLE PRECISION,
    longitude DOUBLE PRECISION,
    distance_km DOUBLE PRECISION,
    blood_types JSON
)
AS $$
BEGIN
    RETURN QUERY
    SELECT 
        bb.id as bank_id,
        bb.name,
        bb.address,
        bb.phone,
        bb.latitude,
        bb.longitude,
        (
            6371 * acos(
                cos(radians(p_latitude)) * cos(radians(bb.latitude)) *
                cos(radians(bb.longitude) - radians(p_longitude)) +
                sin(radians(p_latitude)) * sin(radians(bb.latitude))
            )
        ) as distance_km,
        (
            SELECT json_object_agg(bi.blood_type, bi.units_available)
            FROM blood_inventory bi
            WHERE bi.blood_bank_id = bb.id
            GROUP BY bi.blood_bank_id
        ) as blood_types
    FROM 
        blood_banks bb
    WHERE
        -- Only include blood banks that have the requested blood type if specified
        (p_blood_type IS NULL OR EXISTS (
            SELECT 1 FROM blood_inventory bi 
            WHERE bi.blood_bank_id = bb.id 
            AND bi.blood_type = p_blood_type
            AND bi.units_available > 0
        ))
        AND (
            -- Calculate distance using Haversine formula
            6371 * acos(
                cos(radians(p_latitude)) * cos(radians(bb.latitude)) *
                cos(radians(bb.longitude) - radians(p_longitude)) +
                sin(radians(p_latitude)) * sin(radians(bb.latitude))
            )
        ) <= p_radius_km
    ORDER BY
        distance_km;
END;
$$ LANGUAGE plpgsql; 