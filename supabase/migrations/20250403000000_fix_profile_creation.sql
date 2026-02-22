-- Fix profile creation and improve community chat

-- Create profiles for existing users that don't have one
INSERT INTO profiles (id, full_name)
SELECT 
    id,
    COALESCE(
        raw_user_meta_data->>'full_name', 
        raw_user_meta_data->>'name',
        email,
        'Anonymous User'
    ) as full_name
FROM auth.users
WHERE NOT EXISTS (
    SELECT 1 FROM profiles WHERE profiles.id = auth.users.id
);

-- Make sure we have proper RLS policies for profiles
DROP POLICY IF EXISTS "Users can view all profiles" ON profiles;
CREATE POLICY "Users can view all profiles"
    ON profiles FOR SELECT
    TO authenticated
    USING (true);

-- Create or replace the trigger for creating user profiles automatically
CREATE OR REPLACE FUNCTION public.handle_new_user() 
RETURNS TRIGGER AS $$
BEGIN
    INSERT INTO public.profiles (id, full_name)
    VALUES (
        NEW.id, 
        COALESCE(
            NEW.raw_user_meta_data->>'full_name', 
            NEW.raw_user_meta_data->>'name',
            NEW.email,
            'Anonymous User'
        )
    )
    ON CONFLICT (id) DO UPDATE SET
        full_name = EXCLUDED.full_name,
        updated_at = now();
    RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Recreate the trigger
DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created
    AFTER INSERT ON auth.users
    FOR EACH ROW
    EXECUTE FUNCTION public.handle_new_user();

-- Make sure realtime is enabled for both required tables
ALTER PUBLICATION supabase_realtime ADD TABLE profiles;
ALTER PUBLICATION supabase_realtime ADD TABLE community_chat_messages;

-- Add indices for better performance
CREATE INDEX IF NOT EXISTS idx_profiles_id ON profiles(id);
CREATE INDEX IF NOT EXISTS idx_community_chat_messages_user_id ON community_chat_messages(user_id);

-- Fix permissions - ensure authenticated users can insert community chat messages
ALTER TABLE community_chat_messages
  ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users can insert messages" ON community_chat_messages;
CREATE POLICY "Users can insert messages"
  ON community_chat_messages
  FOR INSERT
  TO authenticated
  WITH CHECK (auth.uid() = user_id);

DROP POLICY IF EXISTS "Everyone can view messages" ON community_chat_messages;
CREATE POLICY "Everyone can view messages"
  ON community_chat_messages
  FOR SELECT
  TO authenticated
  USING (true);

-- Recreate function to mark messages as read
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

-- Grant proper permissions
GRANT EXECUTE ON FUNCTION mark_community_messages_as_read(UUID) TO authenticated; 