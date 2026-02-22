-- Fix blood_banks table to avoid PostGIS dependency

-- Drop existing tables if they exist
DROP TABLE IF EXISTS public.blood_inventory;
DROP TABLE IF EXISTS public.blood_banks CASCADE;

-- Create blood_banks table without geography type
CREATE TABLE IF NOT EXISTS public.blood_banks (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    name TEXT NOT NULL,
    address TEXT NOT NULL,
    phone TEXT,
    email TEXT,
    latitude DOUBLE PRECISION NOT NULL,
    longitude DOUBLE PRECISION NOT NULL,
    website TEXT,
    operating_hours TEXT,
    is_verified BOOLEAN DEFAULT false,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL
);

-- Create blood_inventory table
CREATE TABLE IF NOT EXISTS public.blood_inventory (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    blood_bank_id UUID REFERENCES blood_banks(id) ON DELETE CASCADE NOT NULL,
    blood_type TEXT NOT NULL,
    quantity INTEGER NOT NULL,
    last_updated TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL
);

-- Enable RLS
ALTER TABLE public.blood_banks ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.blood_inventory ENABLE ROW LEVEL SECURITY;

-- Create policies
DO $$
BEGIN
    -- Blood banks policies
    DROP POLICY IF EXISTS "Anyone can view blood banks" ON public.blood_banks;
    CREATE POLICY "Anyone can view blood banks" ON public.blood_banks
      FOR SELECT TO authenticated USING (true);
    
    -- Blood inventory policies
    DROP POLICY IF EXISTS "Anyone can view blood inventory" ON public.blood_inventory;
    CREATE POLICY "Anyone can view blood inventory" ON public.blood_inventory
      FOR SELECT TO authenticated USING (true);
END $$;

-- Create function to find nearby blood banks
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
            SELECT json_object_agg(bi.blood_type, bi.quantity)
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
            AND bi.quantity > 0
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