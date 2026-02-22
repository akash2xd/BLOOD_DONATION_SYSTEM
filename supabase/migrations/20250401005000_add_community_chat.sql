-- Add community chat functionality

-- Drop existing table if it exists
DROP TABLE IF EXISTS public.community_chat_messages CASCADE;
DROP FUNCTION IF EXISTS mark_community_messages_as_read CASCADE;

-- Create community chat messages table
CREATE TABLE IF NOT EXISTS public.community_chat_messages (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
    message TEXT NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT now(),
    read_at TIMESTAMP WITH TIME ZONE
);

-- Enable RLS
ALTER TABLE community_chat_messages ENABLE ROW LEVEL SECURITY;

-- Create indices for better query performance
CREATE INDEX IF NOT EXISTS idx_community_chat_messages_created_at 
ON community_chat_messages(created_at);

CREATE INDEX IF NOT EXISTS idx_community_chat_messages_user_id 
ON community_chat_messages(user_id);

-- Create policies for community chat
DROP POLICY IF EXISTS "Users can view community chat messages" ON community_chat_messages;
CREATE POLICY "Users can view community chat messages"
ON community_chat_messages
FOR SELECT
TO authenticated
USING (true);

DROP POLICY IF EXISTS "Users can insert community chat messages" ON community_chat_messages;
CREATE POLICY "Users can insert community chat messages"
ON community_chat_messages
FOR INSERT
TO authenticated
WITH CHECK (user_id = auth.uid());

DROP POLICY IF EXISTS "Users can update read status of messages" ON community_chat_messages;
CREATE POLICY "Users can update read status of messages"
ON community_chat_messages
FOR UPDATE
TO authenticated
USING (true)
WITH CHECK (
    -- Only allow updating the read_at field, not other fields
    (OLD.id = NEW.id) AND 
    (OLD.user_id = NEW.user_id) AND
    (OLD.message = NEW.message) AND
    (OLD.created_at = NEW.created_at)
);

-- Create function to mark messages as read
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

-- Enable realtime for the chat messages table
ALTER PUBLICATION supabase_realtime ADD TABLE community_chat_messages;

-- Grant execute permission
GRANT EXECUTE ON FUNCTION mark_community_messages_as_read(UUID) TO authenticated; 