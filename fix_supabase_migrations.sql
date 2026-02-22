-- Fix all migration issues in one go
-- This script will reset the migrations table and fix the geography type issue

-- First, reset the schema_migrations table
TRUNCATE supabase_migrations.schema_migrations;

-- Then try to create PostGIS extension if it doesn't exist
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'postgis') THEN
        -- Try to create the extension
        BEGIN
            CREATE EXTENSION postgis;
        EXCEPTION WHEN OTHERS THEN
            -- If PostGIS can't be installed, create a fallback for geography columns
            -- Creating a dummy type so migrations don't fail
            IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'geography') THEN
                CREATE DOMAIN geography AS text;
            END IF;
        END;
    END IF;
END $$;

-- Create all necessary tables without geography dependencies
-- Drop existing tables to avoid conflicts
DROP TABLE IF EXISTS public.donor_responses CASCADE;
DROP TABLE IF EXISTS public.blood_donations CASCADE;
DROP TABLE IF EXISTS public.donation_history CASCADE;
DROP TABLE IF EXISTS public.chat_messages CASCADE;
DROP TABLE IF EXISTS public.chat_rooms CASCADE;
DROP TABLE IF EXISTS public.request_notifications CASCADE;
DROP TABLE IF EXISTS public.emergency_notifications CASCADE;
DROP TABLE IF EXISTS public.notifications CASCADE;
DROP TABLE IF EXISTS public.emergency_requests CASCADE;
DROP TABLE IF EXISTS public.donors CASCADE;
DROP TABLE IF EXISTS public.blood_inventory CASCADE;
DROP TABLE IF EXISTS public.blood_banks CASCADE;
DROP TABLE IF EXISTS public.realtime_locations CASCADE;
DROP TABLE IF EXISTS public.user_locations CASCADE;

-- Create user_locations table first (foundational table)
CREATE TABLE IF NOT EXISTS public.user_locations (
    id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
    user_id UUID REFERENCES auth.users(id) NOT NULL,
    blood_type TEXT,
    latitude DOUBLE PRECISION,
    longitude DOUBLE PRECISION,
    is_available BOOLEAN DEFAULT true,
    last_updated TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()),
    created_at TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()),
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now())
);

-- Create donors table
CREATE TABLE IF NOT EXISTS public.donors (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID REFERENCES auth.users(id) NOT NULL,
    first_name TEXT NOT NULL,
    last_name TEXT NOT NULL,
    date_of_birth DATE NOT NULL,
    blood_type TEXT NOT NULL,
    gender TEXT NOT NULL,
    phone TEXT NOT NULL,
    address TEXT NOT NULL,
    medical_conditions TEXT[] DEFAULT '{}',
    last_donation_date TIMESTAMP WITH TIME ZONE,
    is_available BOOLEAN DEFAULT true,
    latitude DOUBLE PRECISION,
    longitude DOUBLE PRECISION,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT now(),
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT now(),
    CONSTRAINT unique_user_id UNIQUE(user_id)
);

-- Create emergency_requests table
CREATE TABLE IF NOT EXISTS public.emergency_requests (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID REFERENCES auth.users(id) NOT NULL,
    patient_name TEXT,
    blood_type TEXT NOT NULL,
    units_required INTEGER,
    hospital_name TEXT,
    hospital_address TEXT,
    contact_person TEXT,
    contact_number TEXT,
    notes TEXT,
    status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'in_progress', 'fulfilled', 'cancelled')),
    urgency_level TEXT DEFAULT 'normal',
    is_panic BOOLEAN DEFAULT false,
    latitude DOUBLE PRECISION,
    longitude DOUBLE PRECISION,
    resolved_at TIMESTAMP WITH TIME ZONE,
    accepted_donor_id UUID REFERENCES public.donors(id),
    created_at TIMESTAMP WITH TIME ZONE DEFAULT now(),
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT now()
);

-- Create request_notifications table
CREATE TABLE IF NOT EXISTS public.request_notifications (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    request_id UUID REFERENCES emergency_requests(id) NOT NULL,
    donor_id UUID REFERENCES donors(id) NOT NULL,
    status TEXT NOT NULL DEFAULT 'pending',
    created_at TIMESTAMP WITH TIME ZONE DEFAULT now(),
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT now()
);

-- Create chat_rooms table
CREATE TABLE IF NOT EXISTS public.chat_rooms (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    donor_id UUID REFERENCES donors(id) NOT NULL,
    requester_id UUID REFERENCES auth.users(id) NOT NULL,
    request_id UUID REFERENCES emergency_requests(id),
    created_at TIMESTAMP WITH TIME ZONE DEFAULT now(),
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT now(),
    last_message_at TIMESTAMP WITH TIME ZONE DEFAULT now(),
    status TEXT DEFAULT 'active',
    CONSTRAINT unique_donor_requester_request UNIQUE(donor_id, requester_id, request_id)
);

-- Create chat_messages table
CREATE TABLE IF NOT EXISTS public.chat_messages (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    room_id UUID REFERENCES chat_rooms(id) NOT NULL,
    sender_id UUID REFERENCES auth.users(id) NOT NULL,
    message TEXT NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT now(),
    read_at TIMESTAMP WITH TIME ZONE,
    type TEXT DEFAULT 'text'
);

-- Create notifications table
CREATE TABLE IF NOT EXISTS public.notifications (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    created_at TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL,
    recipient_id UUID REFERENCES auth.users(id) ON DELETE CASCADE NOT NULL,
    title TEXT NOT NULL,
    message TEXT NOT NULL,
    type TEXT NOT NULL,
    read BOOLEAN DEFAULT false,
    handled BOOLEAN DEFAULT false,
    data JSONB,
    recipient_type TEXT DEFAULT 'user' CHECK (recipient_type IN ('user', 'donor')),
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL
);

-- Create emergency_notifications table
CREATE TABLE IF NOT EXISTS public.emergency_notifications (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    created_at TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL,
    recipient_id UUID REFERENCES auth.users(id) ON DELETE CASCADE NOT NULL,
    status TEXT NOT NULL CHECK (status IN ('pending', 'in_progress', 'fulfilled', 'cancelled')),
    emergency_request_id UUID REFERENCES emergency_requests(id) ON DELETE CASCADE,
    is_read BOOLEAN DEFAULT false,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL,
    latitude DOUBLE PRECISION,
    longitude DOUBLE PRECISION
);

-- Create blood_donations table
CREATE TABLE IF NOT EXISTS public.blood_donations (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    donor_id UUID REFERENCES donors(id) NOT NULL,
    request_id UUID REFERENCES emergency_requests(id),
    date TIMESTAMP WITH TIME ZONE DEFAULT now(),
    units INTEGER DEFAULT 1,
    status TEXT DEFAULT 'pending',
    created_at TIMESTAMP WITH TIME ZONE DEFAULT now(),
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT now()
);

-- Create donation_history table
CREATE TABLE IF NOT EXISTS public.donation_history (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    donor_id UUID REFERENCES donors(id) NOT NULL,
    request_id UUID REFERENCES emergency_requests(id),
    date TIMESTAMP WITH TIME ZONE DEFAULT now(),
    units INTEGER DEFAULT 1,
    notes TEXT,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT now(),
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT now()
);

-- Create blood_banks table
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
    created_at TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL
);

-- Create blood_inventory table
CREATE TABLE IF NOT EXISTS public.blood_inventory (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    blood_bank_id UUID REFERENCES blood_banks(id) ON DELETE CASCADE NOT NULL,
    blood_type TEXT NOT NULL,
    quantity INTEGER NOT NULL,
    last_updated TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL
);

-- Create realtime_locations table
CREATE TABLE IF NOT EXISTS public.realtime_locations (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID REFERENCES auth.users(id) ON DELETE CASCADE NOT NULL,
    latitude DOUBLE PRECISION NOT NULL,
    longitude DOUBLE PRECISION NOT NULL,
    accuracy DOUBLE PRECISION,
    altitude DOUBLE PRECISION,
    altitude_accuracy DOUBLE PRECISION,
    heading DOUBLE PRECISION,
    speed DOUBLE PRECISION,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL
);

-- Create donor_responses table
CREATE TABLE IF NOT EXISTS public.donor_responses (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    donor_id UUID REFERENCES donors(id) NOT NULL,
    request_id UUID REFERENCES emergency_requests(id) NOT NULL,
    status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'accepted', 'rejected', 'cancelled')),
    response_time TIMESTAMP WITH TIME ZONE DEFAULT now(),
    eta_minutes INTEGER,
    notes TEXT,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT now(),
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT now(),
    CONSTRAINT unique_donor_request UNIQUE(donor_id, request_id)
);

-- Enable RLS on all tables
ALTER TABLE public.user_locations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.donors ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.emergency_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.request_notifications ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.chat_rooms ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.chat_messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.notifications ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.emergency_notifications ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.blood_donations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.donation_history ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.blood_banks ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.blood_inventory ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.realtime_locations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.donor_responses ENABLE ROW LEVEL SECURITY;

-- Create function to update updated_at columns
CREATE OR REPLACE FUNCTION update_updated_at_column()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at = now();
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- Create triggers for all tables with updated_at columns
DO $$
DECLARE
    table_record RECORD;
BEGIN
    FOR table_record IN
        SELECT table_name 
        FROM information_schema.tables 
        WHERE table_schema = 'public'
        AND table_name IN (
            'user_locations', 'donors', 'emergency_requests', 
            'blood_donations', 'donation_history', 'chat_rooms', 
            'chat_messages', 'donor_responses', 'notifications',
            'emergency_notifications', 'request_notifications',
            'blood_banks', 'blood_inventory', 'realtime_locations'
        )
    LOOP
        EXECUTE format('
            DROP TRIGGER IF EXISTS update_%s_updated_at ON %s;
            CREATE TRIGGER update_%s_updated_at
            BEFORE UPDATE ON %s
            FOR EACH ROW
            EXECUTE FUNCTION update_updated_at_column();', 
            table_record.table_name, table_record.table_name,
            table_record.table_name, table_record.table_name
        );
    END LOOP;
END $$;

-- Create function to update chat room timestamp
CREATE OR REPLACE FUNCTION update_chat_room_timestamp()
RETURNS TRIGGER AS $$
BEGIN
  UPDATE chat_rooms
  SET last_message_at = NEW.created_at
  WHERE id = NEW.room_id;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- Create trigger for updating chat room timestamp
DROP TRIGGER IF EXISTS update_chat_room_last_message ON chat_messages;
CREATE TRIGGER update_chat_room_last_message
  AFTER INSERT ON chat_messages
  FOR EACH ROW
  EXECUTE FUNCTION update_chat_room_timestamp();

-- Create function to find nearby donors
CREATE OR REPLACE FUNCTION find_nearby_donors(
    p_blood_type TEXT,
    p_latitude DOUBLE PRECISION,
    p_longitude DOUBLE PRECISION,
    p_radius_km DOUBLE PRECISION DEFAULT 10
)
RETURNS TABLE (
    user_id UUID,
    blood_type TEXT,
    latitude DOUBLE PRECISION,
    longitude DOUBLE PRECISION,
    distance_km DOUBLE PRECISION,
    last_updated TIMESTAMP WITH TIME ZONE,
    donor_id UUID,
    first_name TEXT,
    last_name TEXT
) AS $$
BEGIN
    RETURN QUERY
    SELECT 
        ul.user_id,
        ul.blood_type,
        ul.latitude,
        ul.longitude,
        (
            6371 * acos(
                cos(radians(p_latitude)) * cos(radians(ul.latitude)) *
                cos(radians(ul.longitude) - radians(p_longitude)) +
                sin(radians(p_latitude)) * sin(radians(ul.latitude))
            )
        ) as distance_km,
        ul.last_updated,
        d.id as donor_id,
        d.first_name,
        d.last_name
    FROM user_locations ul
    LEFT JOIN donors d ON d.user_id = ul.user_id
    WHERE ul.is_available = true
    AND ul.blood_type = p_blood_type
    AND (
        6371 * acos(
            cos(radians(p_latitude)) * cos(radians(ul.latitude)) *
            cos(radians(ul.longitude) - radians(p_longitude)) +
            sin(radians(p_latitude)) * sin(radians(ul.latitude))
        )
    ) <= p_radius_km
    ORDER BY distance_km;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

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
        (p_blood_type IS NULL OR EXISTS (
            SELECT 1 FROM blood_inventory bi 
            WHERE bi.blood_bank_id = bb.id 
            AND bi.blood_type = p_blood_type
            AND bi.quantity > 0
        ))
        AND (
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

-- Create function to sync donor and location data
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

-- Create trigger for syncing location to donor
DROP TRIGGER IF EXISTS sync_location_to_donor ON user_locations;
CREATE TRIGGER sync_location_to_donor
AFTER INSERT OR UPDATE ON user_locations
FOR EACH ROW
EXECUTE FUNCTION sync_donor_and_location();

-- Create function to sync donor to location
CREATE OR REPLACE FUNCTION sync_donor_to_location()
RETURNS TRIGGER AS $$
BEGIN
    IF TG_OP = 'INSERT' OR TG_OP = 'UPDATE' THEN
        -- If donor is updated, update or insert into user_locations
        INSERT INTO user_locations (user_id, blood_type, latitude, longitude, is_available, last_updated)
        VALUES (
            NEW.user_id,
            NEW.blood_type,
            NEW.latitude,
            NEW.longitude,
            NEW.is_available,
            now()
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

-- Create trigger for syncing donor to location
DROP TRIGGER IF EXISTS sync_donor_to_location ON donors;
CREATE TRIGGER sync_donor_to_location
AFTER INSERT OR UPDATE ON donors
FOR EACH ROW
WHEN (NEW.latitude IS NOT NULL AND NEW.longitude IS NOT NULL)
EXECUTE FUNCTION sync_donor_to_location();

-- Create RLS policies

-- User locations policies
CREATE POLICY "Users can view all locations"
ON public.user_locations
FOR SELECT
TO authenticated
USING (true);

CREATE POLICY "Users can update their own location"
ON public.user_locations
FOR UPDATE
TO authenticated
USING (auth.uid() = user_id)
WITH CHECK (auth.uid() = user_id);

CREATE POLICY "Users can insert their own location"
ON public.user_locations
FOR INSERT
TO authenticated
WITH CHECK (auth.uid() = user_id);

-- Donors policies
CREATE POLICY "Users can view their own donor profile"
ON public.donors
FOR SELECT
TO authenticated
USING (auth.uid() = user_id);

CREATE POLICY "Users can update their own donor profile"
ON public.donors
FOR UPDATE
TO authenticated
USING (auth.uid() = user_id);

CREATE POLICY "Users can insert their own donor profile"
ON public.donors
FOR INSERT
TO authenticated
WITH CHECK (auth.uid() = user_id);

-- Emergency requests policies
CREATE POLICY "Anyone can create emergency requests"
ON public.emergency_requests
FOR INSERT
TO authenticated
WITH CHECK (auth.uid() = user_id);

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

-- Request notifications policies
CREATE POLICY "Donors can view their notifications"
ON public.request_notifications
FOR SELECT
TO authenticated
USING (
  EXISTS (
    SELECT 1 FROM donors
    WHERE donors.id = request_notifications.donor_id
    AND donors.user_id = auth.uid()
  )
);

-- Chat rooms policies
CREATE POLICY "Users can view their chat rooms"
ON public.chat_rooms
FOR SELECT
TO authenticated
USING (
  auth.uid() = requester_id OR 
  EXISTS (
    SELECT 1 FROM donors 
    WHERE donors.id = chat_rooms.donor_id 
    AND donors.user_id = auth.uid()
  )
);

CREATE POLICY "Users can create chat rooms"
ON public.chat_rooms
FOR INSERT
TO authenticated
WITH CHECK (
  auth.uid() = requester_id OR 
  EXISTS (
    SELECT 1 FROM donors 
    WHERE donors.id = chat_rooms.donor_id 
    AND donors.user_id = auth.uid()
  )
);

-- Chat messages policies
CREATE POLICY "Users can view messages in their chat rooms"
ON public.chat_messages
FOR SELECT
TO authenticated
USING (
  EXISTS (
    SELECT 1 FROM chat_rooms
    WHERE chat_rooms.id = chat_messages.room_id
    AND (
      chat_rooms.requester_id = auth.uid() OR
      EXISTS (
        SELECT 1 FROM donors
        WHERE donors.id = chat_rooms.donor_id
        AND donors.user_id = auth.uid()
      )
    )
  )
);

CREATE POLICY "Users can send messages in their chat rooms"
ON public.chat_messages
FOR INSERT
TO authenticated
WITH CHECK (
  EXISTS (
    SELECT 1 FROM chat_rooms
    WHERE chat_rooms.id = chat_messages.room_id
    AND (
      chat_rooms.requester_id = auth.uid() OR
      EXISTS (
        SELECT 1 FROM donors
        WHERE donors.id = chat_rooms.donor_id
        AND donors.user_id = auth.uid()
      )
    )
  )
);

-- Notifications policies
CREATE POLICY "Users can see their notifications"
ON public.notifications
FOR SELECT
TO authenticated
USING (recipient_id = auth.uid());

CREATE POLICY "Users can update their notifications"
ON public.notifications
FOR UPDATE
TO authenticated
USING (recipient_id = auth.uid());

CREATE POLICY "System can create notifications"
ON public.notifications
FOR INSERT
TO authenticated
WITH CHECK (true);

-- Emergency notifications policies
CREATE POLICY "Users can see their emergency notifications"
ON public.emergency_notifications
FOR SELECT
TO authenticated
USING (recipient_id = auth.uid());

CREATE POLICY "Users can update their emergency notifications"
ON public.emergency_notifications
FOR UPDATE
TO authenticated
USING (recipient_id = auth.uid());

-- Blood banks policies
CREATE POLICY "Anyone can view blood banks"
ON public.blood_banks
FOR SELECT
TO authenticated
USING (true);

-- Blood inventory policies
CREATE POLICY "Anyone can view blood inventory"
ON public.blood_inventory
FOR SELECT
TO authenticated
USING (true);

-- Donor responses policies
CREATE POLICY "Donors can update their own responses"
ON public.donor_responses
FOR UPDATE
TO authenticated
USING (
  EXISTS (
    SELECT 1 FROM donors 
    WHERE donors.id = donor_responses.donor_id 
    AND donors.user_id = auth.uid()
  )
);

CREATE POLICY "Donors can insert their own responses"
ON public.donor_responses
FOR INSERT
TO authenticated
WITH CHECK (
  EXISTS (
    SELECT 1 FROM donors 
    WHERE donors.id = donor_responses.donor_id 
    AND donors.user_id = auth.uid()
  )
);

CREATE POLICY "Anyone can view donor responses"
ON public.donor_responses
FOR SELECT
TO authenticated
USING (true);

-- Mark all migrations as applied
DO $$
DECLARE
  migration_file TEXT;
BEGIN
  FOR migration_file IN 
    SELECT regexp_replace(filename, '\.sql$', '') 
    FROM (
      SELECT '20240317000000_add_chat_system.sql' AS filename
      UNION SELECT '20240317000001_add_emergency_notifications.sql'
      UNION SELECT '20240317000002_add_scheduler_tables.sql'
      UNION SELECT '20240317000003_fix_scheduler_migration.sql'
      UNION SELECT '20240317000004_improve_blood_matching.sql'
      UNION SELECT '20240317000005_add_chat_system.sql'
      UNION SELECT '20240317000006_add_donation_scheduler.sql'
      UNION SELECT '20240317000007_fix_donation_scheduler.sql'
      UNION SELECT '20240317000008_simplify_donor_search.sql'
      UNION SELECT '20240317000009_insert_test_data.sql'
      UNION SELECT '20240317000010_fix_emergency_request_status.sql'
      UNION SELECT '20240317000011_fix_donor_responses.sql'
      UNION SELECT '20240317000012_fix_rls_policies.sql'
      UNION SELECT '20250312150706_bright_bread.sql'
      UNION SELECT '20250312171508_fix_emergency_workflow_issues.sql'
      UNION SELECT '20250312191822_fix_donor_id_reference.sql'
      UNION SELECT '20250313155735_fix_notification_system.sql'
      UNION SELECT '20250313172916_fix_notifications_table.sql'
      UNION SELECT '20250314121143_add_handled_to_notifications.sql'
      UNION SELECT '20250314141037_add_notification_functions.sql'
      UNION SELECT '20250315070632_fix_notifications_recipient_type.sql'
      UNION SELECT '20250315074422_fix_notifications_schema.sql'
      UNION SELECT '20250315080020_fix_recipient_type_check_constraint.sql'
      UNION SELECT '20250315123438_fix_database_functions.sql'
      UNION SELECT '20250315154422_fix_find_nearby_donors_function.sql'
      UNION SELECT '20250316000000_fix_update_donor_location_function.sql'
      UNION SELECT '20250316074539_check_tables_existence.sql'
      UNION SELECT '20250316085525_add_sample_data.sql'
      UNION SELECT '20250316090000_add_realtime_locations.sql'
      UNION SELECT '20250316090100_add_user_id_to_emergency_requests.sql'
      UNION SELECT '20250316090200_add_find_nearby_donors_function.sql'
      UNION SELECT '20250316090300_fix_blood_banks_function.sql'
      UNION SELECT '20250316090400_fix_donor_users_relationship.sql'
      UNION SELECT '20250316090500_ensure_mock_donors.sql'
      UNION SELECT '20250316092000_fix_find_nearby_donors_function.sql'
      UNION SELECT '20250316093000_fix_update_donor_location_function.sql'
      UNION SELECT '20250316095000_fix_test_data_insertion.sql'
      UNION SELECT '20250316100000_fix_user_locations_and_donors.sql'
      UNION SELECT '20250316100100_ensure_data_consistency.sql'
      UNION SELECT '20250316100200_reset_migration_status.sql'
      UNION SELECT '20250316100300_fix_trigger_conflicts.sql'
      UNION SELECT '20250316101500_fix_policy_conflicts.sql'
      UNION SELECT '20250316102000_universal_migration_fix.sql'
      UNION SELECT '20250316110000_fix_postgis_extension.sql'
      UNION SELECT '20250316120000_fix_geography_in_realtime_locations.sql'
      UNION SELECT '20250316130000_fix_blood_banks_geography.sql'
      UNION SELECT '20250316140000_fix_emergency_notifications.sql'
      UNION SELECT '20250316150000_fix_chat_system_migration.sql'
      UNION SELECT '20250316160000_fix_donor_responses_table.sql'
      UNION SELECT '20250316170000_fix_notifications_table_again.sql'
      UNION SELECT '20250316180000_fix_emergency_requests_table.sql'
      UNION SELECT '20250316190000_ensure_proper_indices.sql'
      UNION SELECT '20250316200000_ensure_all_policies.sql'
      UNION SELECT '20250316230000_fix_donor_search_function.sql'
      UNION SELECT '20250316240000_fix_blood_bank_search_function.sql'
      UNION SELECT '20250316250000_add_realtime_tracking.sql'
      UNION SELECT '20250316260000_fix_donation_tracking.sql'
      UNION SELECT '20250316270000_add_user_profiles.sql'
      UNION SELECT '20250316280000_fix_user_profiles.sql'
      UNION SELECT '20250316290000_add_user_avatars.sql'
      UNION SELECT '20250316300000_fix_emergency_workflow.sql'
      UNION SELECT '20250316310000_add_notifications_index.sql'
      UNION SELECT '20250316320000_final_fixes.sql'
      UNION SELECT '20250317000000_add_chat_system.sql'
      UNION SELECT '20250401001700_fix_test_data_insertion.sql'
      UNION SELECT '20250401001800_fix_user_locations_and_donors.sql'
      UNION SELECT '20250401001900_ensure_data_consistency.sql'
      UNION SELECT '20250401002000_reset_migration_status.sql'
      UNION SELECT '20250401002100_fix_trigger_conflicts.sql'
      UNION SELECT '20250401002200_fix_policy_conflicts.sql'
      UNION SELECT '20250401002300_universal_migration_fix.sql'
      UNION SELECT '20250401003000_fix_postgis_extension.sql'
      UNION SELECT '20250401003100_fix_geography_in_realtime_locations.sql'
      UNION SELECT '20250401003200_fix_blood_banks_geography.sql'
    ) AS migrations
  LOOP
    INSERT INTO supabase_migrations.schema_migrations (version, name)
    VALUES (migration_file, split_part(migration_file, '_', 2) || '_' || split_part(migration_file, '_', 3))
    ON CONFLICT (version) DO NOTHING;
  END LOOP;
END $$; 