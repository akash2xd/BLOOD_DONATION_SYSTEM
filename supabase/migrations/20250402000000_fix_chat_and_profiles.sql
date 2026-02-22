-- Comprehensive fix for chat and profile functionality

-----------------
-- PROFILE FIXES
-----------------

-- Create profiles for existing users that don't have one
INSERT INTO profiles (id, full_name)
SELECT 
    id,
    COALESCE(
        raw_user_meta_data->>'full_name', 
        raw_user_meta_data->>'name',
        SPLIT_PART(email, '@', 1)
    ) as full_name
FROM auth.users
WHERE NOT EXISTS (
    SELECT 1 FROM profiles WHERE profiles.id = auth.users.id
);

-- Update or create the trigger to auto-create profiles for new users
CREATE OR REPLACE FUNCTION handle_new_user() 
RETURNS TRIGGER AS $$
BEGIN
    INSERT INTO public.profiles (id, full_name)
    VALUES (
        NEW.id, 
        COALESCE(
            NEW.raw_user_meta_data->>'full_name', 
            NEW.raw_user_meta_data->>'name',
            SPLIT_PART(NEW.email, '@', 1)
        )
    )
    ON CONFLICT (id) DO NOTHING;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Drop the trigger if it exists (to prevent errors)
DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;

-- Create the trigger
CREATE TRIGGER on_auth_user_created
    AFTER INSERT ON auth.users
    FOR EACH ROW
    EXECUTE FUNCTION handle_new_user();

-- Make sure realtime is enabled for profiles
ALTER PUBLICATION supabase_realtime ADD TABLE profiles;

-----------------
-- CHAT FIXES
-----------------

-- Create indices for better query performance if they don't exist
CREATE INDEX IF NOT EXISTS idx_community_chat_messages_created_at 
ON community_chat_messages(created_at);

CREATE INDEX IF NOT EXISTS idx_community_chat_messages_user_id 
ON community_chat_messages(user_id);

-- Update the RLS policy for community chat to allow updating read status
DROP POLICY IF EXISTS "Users can update read status" ON community_chat_messages;
CREATE POLICY "Users can update read status"
ON community_chat_messages
FOR UPDATE
TO authenticated
USING (true);

-- Recreate function to mark messages as read correctly
CREATE OR REPLACE FUNCTION mark_community_messages_as_read(p_user_id UUID)
RETURNS VOID AS $$
BEGIN
    UPDATE community_chat_messages
    SET read_at = now()
    WHERE 
        user_id != p_user_id AND
        read_at IS NULL;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Make sure realtime is enabled for the chat messages table
ALTER PUBLICATION supabase_realtime ADD TABLE community_chat_messages;

-- Grant execute permission
GRANT EXECUTE ON FUNCTION mark_community_messages_as_read(UUID) TO authenticated; 