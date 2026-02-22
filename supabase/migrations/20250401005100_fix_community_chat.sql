-- Fix community chat functionality

-- Drop existing function
DROP FUNCTION IF EXISTS mark_community_messages_as_read CASCADE;

-- Create indices for better query performance if they don't exist
CREATE INDEX IF NOT EXISTS idx_community_chat_messages_created_at 
ON community_chat_messages(created_at);

CREATE INDEX IF NOT EXISTS idx_community_chat_messages_user_id 
ON community_chat_messages(user_id);

-- Update RLS policy for community chat to allow updating read status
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
DO $$
BEGIN
    -- Check if the table is already in the publication
    IF NOT EXISTS (
        SELECT 1
        FROM pg_publication_tables
        WHERE pubname = 'supabase_realtime'
        AND schemaname = 'public'
        AND tablename = 'community_chat_messages'
    ) THEN
        -- Add table to the publication
        ALTER PUBLICATION supabase_realtime ADD TABLE community_chat_messages;
    END IF;
END
$$;

-- Grant execute permission
GRANT EXECUTE ON FUNCTION mark_community_messages_as_read(UUID) TO authenticated; 