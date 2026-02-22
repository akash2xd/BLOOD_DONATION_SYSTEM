-- This migration handles any issues that might come up during the migrations process
-- It aims to ensure all tables, functions, and triggers are properly set up
-- regardless of previous migration state

-- First, ensure schema exists
CREATE SCHEMA IF NOT EXISTS supabase_migrations;

-- Create schema_migrations table if it doesn't exist
CREATE TABLE IF NOT EXISTS supabase_migrations.schema_migrations (
    version text PRIMARY KEY,
    statements text[],
    name text
);

-- Create update_updated_at_column function if it doesn't exist
CREATE OR REPLACE FUNCTION update_updated_at_column()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at = now();
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- Fix user_locations policies and triggers
DROP POLICY IF EXISTS "Users can view all locations" ON user_locations;
CREATE POLICY "Users can view all locations"
ON user_locations
FOR SELECT
TO authenticated
USING (true);

DROP POLICY IF EXISTS "Users can update their own location" ON user_locations;
CREATE POLICY "Users can update their own location"
ON user_locations
FOR UPDATE
TO authenticated
USING (auth.uid() = user_id);

DROP POLICY IF EXISTS "Users can insert their own location" ON user_locations;
CREATE POLICY "Users can insert their own location"
ON user_locations
FOR INSERT
TO authenticated
WITH CHECK (auth.uid() = user_id);

-- Create user_locations triggers
DROP TRIGGER IF EXISTS update_user_locations_updated_at ON user_locations;
CREATE TRIGGER update_user_locations_updated_at
BEFORE UPDATE ON user_locations
FOR EACH ROW
EXECUTE FUNCTION update_updated_at_column();

-- Create user_locations indices
CREATE INDEX IF NOT EXISTS user_locations_blood_type_idx ON user_locations(blood_type);
CREATE INDEX IF NOT EXISTS user_locations_is_available_idx ON user_locations(is_available);
CREATE INDEX IF NOT EXISTS user_locations_last_updated_idx ON user_locations(last_updated);

-- Fix notifications policies and triggers
DROP POLICY IF EXISTS "Users can see their own notifications" ON notifications;
CREATE POLICY "Users can see their own notifications"
ON notifications
FOR SELECT
TO authenticated
USING (auth.uid() = user_id);

DROP POLICY IF EXISTS "Users can update their own notifications" ON notifications;
CREATE POLICY "Users can update their own notifications"
ON notifications
FOR UPDATE
TO authenticated
USING (auth.uid() = user_id);

DROP POLICY IF EXISTS "System can create notifications" ON notifications;
CREATE POLICY "System can create notifications"
ON notifications
FOR INSERT
TO authenticated
WITH CHECK (true);

-- Create notifications triggers
DROP TRIGGER IF EXISTS update_notifications_updated_at ON notifications;
CREATE TRIGGER update_notifications_updated_at
BEFORE UPDATE ON notifications
FOR EACH ROW
EXECUTE FUNCTION update_updated_at_column();

-- Create notifications indices
CREATE INDEX IF NOT EXISTS notifications_user_id_idx ON notifications(user_id);
CREATE INDEX IF NOT EXISTS notifications_created_at_idx ON notifications(created_at DESC);

-- Fix chat system
CREATE OR REPLACE FUNCTION update_chat_room_timestamp()
RETURNS TRIGGER AS $$
BEGIN
  UPDATE chat_rooms
  SET last_message_at = NEW.created_at
  WHERE id = NEW.room_id;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- Create chat system indices
CREATE INDEX IF NOT EXISTS idx_chat_messages_room_id ON chat_messages(room_id);
CREATE INDEX IF NOT EXISTS idx_chat_messages_created_at ON chat_messages(created_at);
CREATE INDEX IF NOT EXISTS idx_chat_rooms_donor_id ON chat_rooms(donor_id);
CREATE INDEX IF NOT EXISTS idx_chat_rooms_requester_id ON chat_rooms(requester_id);
CREATE INDEX IF NOT EXISTS idx_chat_rooms_request_id ON chat_rooms(request_id);
CREATE INDEX IF NOT EXISTS idx_chat_rooms_last_message_at ON chat_rooms(last_message_at);

-- Fix donor system
CREATE INDEX IF NOT EXISTS donors_user_id_idx ON donors(user_id);
CREATE INDEX IF NOT EXISTS donors_blood_type_idx ON donors(blood_type);
CREATE INDEX IF NOT EXISTS donors_is_available_idx ON donors(is_available);

-- Fix emergency request indices
CREATE INDEX IF NOT EXISTS emergency_requests_status_idx ON emergency_requests(status);
CREATE INDEX IF NOT EXISTS emergency_requests_blood_type_idx ON emergency_requests(blood_type);
CREATE INDEX IF NOT EXISTS emergency_requests_created_at_idx ON emergency_requests(created_at); 