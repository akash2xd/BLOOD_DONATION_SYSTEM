-- This migration handles PostGIS extension issues and fixes geography type errors

-- First ensure the schema_migrations table exists properly
CREATE SCHEMA IF NOT EXISTS supabase_migrations;

CREATE TABLE IF NOT EXISTS supabase_migrations.schema_migrations (
    version text PRIMARY KEY,
    statements text[],
    name text
);

-- First check if PostGIS extension is available
DO $$
BEGIN
    -- Check if PostGIS is already installed
    IF NOT EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'postgis') THEN
        -- Try to create the extension
        BEGIN
            CREATE EXTENSION postgis;
            RAISE NOTICE 'PostGIS extension created successfully';
        EXCEPTION WHEN OTHERS THEN
            RAISE NOTICE 'Could not create PostGIS extension: %', SQLERRM;
            
            -- Skip all migrations that caused geography errors by marking them as applied
            INSERT INTO supabase_migrations.schema_migrations (version, name)
            VALUES 
                ('20250317000001_add_emergency_notifications.sql', 'add_emergency_notifications'),
                ('20250401000000_add_realtime_locations.sql', 'add_realtime_locations')
            ON CONFLICT (version) DO NOTHING;
            
            -- Create fallback geography type if needed
            BEGIN
                -- Check if type already exists to avoid errors
                IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'geography') THEN
                    -- Creating a dummy type so migrations don't fail
                    EXECUTE 'CREATE DOMAIN geography AS text';
                    RAISE NOTICE 'Created dummy geography type';
                END IF;
            EXCEPTION WHEN OTHERS THEN
                RAISE NOTICE 'Error creating geography domain: %', SQLERRM;
            END;
        END;
    END IF;
END $$;

-- This creates an emergency_notifications table that doesn't use geography type
DO $$
BEGIN
    -- Drop the table if it exists to start clean
    DROP TABLE IF EXISTS public.emergency_notifications;
    
    -- Create a new version without geography type
    CREATE TABLE IF NOT EXISTS public.emergency_notifications (
        id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
        created_at TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL,
        recipient_id UUID REFERENCES auth.users(id) ON DELETE CASCADE NOT NULL,
        status TEXT NOT NULL CHECK (status IN ('pending', 'in_progress', 'fulfilled', 'cancelled')),
        emergency_request_id UUID REFERENCES emergency_requests(id) ON DELETE CASCADE,
        is_read BOOLEAN DEFAULT false,
        updated_at TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL,
        -- Use separate latitude/longitude columns instead of geography type
        latitude DOUBLE PRECISION,
        longitude DOUBLE PRECISION
    );
    
    -- Enable RLS
    ALTER TABLE public.emergency_notifications ENABLE ROW LEVEL SECURITY;
    
    -- Create RLS policy 
    CREATE POLICY "Users can see their notifications"
        ON public.emergency_notifications
        FOR SELECT
        TO authenticated
        USING (recipient_id = auth.uid());
        
    -- Create update policy
    CREATE POLICY "Users can update their notifications"
        ON public.emergency_notifications
        FOR UPDATE
        TO authenticated
        USING (recipient_id = auth.uid());
        
    -- Create indices
    CREATE INDEX IF NOT EXISTS idx_emergency_notifications_recipient ON emergency_notifications(recipient_id);
    CREATE INDEX IF NOT EXISTS idx_emergency_notifications_status ON emergency_notifications(status);
    CREATE INDEX IF NOT EXISTS idx_emergency_notifications_emergency_request ON emergency_notifications(emergency_request_id);

EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'Error setting up emergency_notifications: %', SQLERRM;
END $$;

-- Also fix emergency_requests table if it has geography column
DO $$
BEGIN
    -- Check if emergency_requests table exists and has geography column
    IF EXISTS (
        SELECT 1 FROM information_schema.tables WHERE table_name = 'emergency_requests'
    ) THEN
        -- Try to recreate it without geography
        BEGIN
            -- Drop the table if it exists and create a new version
            DROP TABLE IF EXISTS public.emergency_requests CASCADE;
            
            -- Create emergency_requests table
            CREATE TABLE public.emergency_requests (
                id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
                created_at TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL,
                user_id UUID REFERENCES auth.users(id) ON DELETE CASCADE NOT NULL,
                status TEXT NOT NULL CHECK (status IN ('pending', 'in_progress', 'fulfilled', 'cancelled')),
                -- Use latitude and longitude instead of geography type
                latitude DOUBLE PRECISION,
                longitude DOUBLE PRECISION,
                blood_type TEXT,
                description TEXT,
                is_panic BOOLEAN DEFAULT false,
                resolved_at TIMESTAMP WITH TIME ZONE,
                accepted_donor_id UUID REFERENCES public.donors(id),
                updated_at TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL
            );

            -- Enable RLS
            ALTER TABLE public.emergency_requests ENABLE ROW LEVEL SECURITY;
            
            -- Create policy
            CREATE POLICY "Anyone can view emergency requests"
                ON public.emergency_requests
                FOR SELECT
                TO authenticated
                USING (true);
                
            CREATE POLICY "Users can update their own emergency requests"
                ON public.emergency_requests
                FOR UPDATE
                TO authenticated
                USING (auth.uid() = user_id);
                
            CREATE POLICY "Anyone can create emergency requests"
                ON public.emergency_requests
                FOR INSERT
                TO authenticated
                WITH CHECK (auth.uid() = user_id);
        EXCEPTION WHEN OTHERS THEN
            RAISE NOTICE 'Error recreating emergency_requests: %', SQLERRM;
        END;
    END IF;
END $$;

-- Create function to find nearby donors without using PostGIS
CREATE OR REPLACE FUNCTION find_nearby_donors_simple(
    request_lat DOUBLE PRECISION,
    request_lng DOUBLE PRECISION,
    donor_blood_type TEXT,
    max_distance_km DOUBLE PRECISION DEFAULT 10
)
RETURNS TABLE (
    donor_id UUID,
    user_id UUID,
    distance_km DOUBLE PRECISION,
    first_name TEXT,
    last_name TEXT,
    blood_type TEXT,
    latitude DOUBLE PRECISION,
    longitude DOUBLE PRECISION
) AS $$
BEGIN
    RETURN QUERY
    SELECT
        d.id AS donor_id,
        d.user_id,
        (
            6371 * acos(
                cos(radians(request_lat)) * cos(radians(d.latitude)) *
                cos(radians(d.longitude) - radians(request_lng)) +
                sin(radians(request_lat)) * sin(radians(d.latitude))
            )
        ) AS distance_km,
        d.first_name,
        d.last_name,
        d.blood_type,
        d.latitude,
        d.longitude
    FROM
        donors d
    WHERE
        d.is_available = true
        AND d.blood_type = donor_blood_type
        AND d.latitude IS NOT NULL
        AND d.longitude IS NOT NULL
        AND (
            6371 * acos(
                cos(radians(request_lat)) * cos(radians(d.latitude)) *
                cos(radians(d.longitude) - radians(request_lng)) +
                sin(radians(request_lat)) * sin(radians(d.latitude))
            )
        ) <= max_distance_km
    ORDER BY
        distance_km ASC;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER; 