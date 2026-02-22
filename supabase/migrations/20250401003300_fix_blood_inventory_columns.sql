-- Fix blood_banks status column and blood_inventory units_available issue

-- 1. Add status column to blood_banks table
ALTER TABLE public.blood_banks 
ADD COLUMN IF NOT EXISTS status TEXT DEFAULT 'active';

-- Create index on status column
CREATE INDEX IF NOT EXISTS idx_blood_banks_status ON blood_banks(status);

-- 2. Modify blood_inventory table to include units_available
-- First, check if we need to rename or add a new column
DO $$
BEGIN
    -- If the table has 'quantity' but no 'units_available', rename it
    IF EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'blood_inventory' 
        AND column_name = 'quantity'
    ) AND NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'blood_inventory' 
        AND column_name = 'units_available'
    ) THEN
        ALTER TABLE public.blood_inventory RENAME COLUMN quantity TO units_available;
    -- If there's no 'quantity' and no 'units_available', add the new column
    ELSIF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'blood_inventory' 
        AND column_name = 'units_available'
    ) THEN
        ALTER TABLE public.blood_inventory ADD COLUMN units_available INTEGER NOT NULL DEFAULT 0;
    END IF;
END $$;

-- Create index on blood type and bank id
CREATE INDEX IF NOT EXISTS idx_blood_inventory_blood_type ON blood_inventory(blood_type);
CREATE INDEX IF NOT EXISTS idx_blood_inventory_blood_bank_id ON blood_inventory(blood_bank_id);

-- Update find_nearby_blood_banks function to account for column changes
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
        bb.status = 'active'
        -- Only include blood banks that have the requested blood type if specified
        AND (p_blood_type IS NULL OR EXISTS (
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