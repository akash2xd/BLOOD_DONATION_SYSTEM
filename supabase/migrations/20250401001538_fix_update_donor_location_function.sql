-- Drop existing function
DO $$
BEGIN
    -- Drop with parameters
    DROP FUNCTION IF EXISTS public.update_donor_location(uuid, double precision, double precision, boolean);
    
    -- Also try dropping without parameters
    BEGIN
        DROP FUNCTION public.update_donor_location();
    EXCEPTION WHEN OTHERS THEN
        -- Ignore any errors
    END;
END $$;

-- Create a new version
CREATE OR REPLACE FUNCTION public.update_donor_location_v2(
    p_user_id UUID,
    p_latitude DOUBLE PRECISION,
    p_longitude DOUBLE PRECISION,
    p_is_available BOOLEAN DEFAULT true
)
RETURNS JSONB AS $$
DECLARE
    result JSONB;
    donor_record RECORD;
BEGIN
    -- Check if the donor exists
    SELECT * INTO donor_record
    FROM donors
    WHERE user_id = p_user_id;
    
    IF NOT FOUND THEN
        -- Return an error
        RETURN jsonb_build_object(
            'success', false,
            'message', 'Donor not found'
        );
    END IF;
    
    -- Update the donor's location
    UPDATE donors
    SET
        latitude = p_latitude,
        longitude = p_longitude,
        is_available = p_is_available,
        updated_at = now()
    WHERE user_id = p_user_id
    RETURNING id, first_name, last_name, blood_type, latitude, longitude, is_available
    INTO donor_record;
    
    -- Also update the user_locations table if it exists
    IF EXISTS (
        SELECT 1 FROM information_schema.tables
        WHERE table_schema = 'public'
        AND table_name = 'user_locations'
    ) THEN
        INSERT INTO user_locations (
            user_id, latitude, longitude, is_available, blood_type, last_updated
        )
        VALUES (
            p_user_id, p_latitude, p_longitude, p_is_available, 
            donor_record.blood_type, now()
        )
        ON CONFLICT (user_id)
        DO UPDATE SET
            latitude = p_latitude,
            longitude = p_longitude,
            is_available = p_is_available,
            last_updated = now();
    END IF;
    
    -- Build the result
    result := jsonb_build_object(
        'success', true,
        'donor', jsonb_build_object(
            'id', donor_record.id,
            'first_name', donor_record.first_name,
            'last_name', donor_record.last_name,
            'blood_type', donor_record.blood_type,
            'latitude', donor_record.latitude,
            'longitude', donor_record.longitude,
            'is_available', donor_record.is_available
        )
    );
    
    RETURN result;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;
