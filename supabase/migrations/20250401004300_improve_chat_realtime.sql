-- Improve real-time chat functionality in the database
-- Ensures chat messages are properly published for real-time delivery

-- First make sure the chat_messages table exists
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM information_schema.tables WHERE table_name = 'chat_messages') THEN
        RAISE NOTICE 'chat_messages table does not exist, skipping realtime improvements';
        RETURN;
    END IF;
END $$;

-- Enable real-time features for chat tables

-- Enable publication for tables - handle this separately to avoid syntax errors
DO $$
BEGIN
    -- Check if publication exists
    IF NOT EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') THEN
        -- Create the publication if it doesn't exist
        EXECUTE 'CREATE PUBLICATION supabase_realtime FOR ALL TABLES';
    END IF;
    
    -- Make sure our tables are in the publication
    -- We need to add them one by one with error handling
    BEGIN
        EXECUTE 'ALTER PUBLICATION supabase_realtime ADD TABLE chat_rooms';
    EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE 'Could not add chat_rooms to publication: %', SQLERRM;
    END;
    
    BEGIN
        EXECUTE 'ALTER PUBLICATION supabase_realtime ADD TABLE chat_messages';
    EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE 'Could not add chat_messages to publication: %', SQLERRM;
    END;
END $$;

-- Drop and recreate function to handle message read status updates
CREATE OR REPLACE FUNCTION update_message_read_status()
RETURNS TRIGGER AS $$
BEGIN
    -- Update read_at timestamp when a message is read
    IF NEW.read_at IS NOT NULL AND OLD.read_at IS NULL THEN
        -- Notify the sender that their message was read
        PERFORM pg_notify(
            'new_message_read',
            json_build_object(
                'room_id', NEW.room_id,
                'message_id', NEW.id,
                'read_at', NEW.read_at
            )::text
        );
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- Create trigger for message read status if it doesn't exist
DROP TRIGGER IF EXISTS update_message_read_status_trigger ON chat_messages;
CREATE TRIGGER update_message_read_status_trigger
AFTER UPDATE OF read_at ON chat_messages
FOR EACH ROW
EXECUTE FUNCTION update_message_read_status();

-- Improve the existing function to update chat room timestamp
CREATE OR REPLACE FUNCTION update_chat_room_timestamp()
RETURNS TRIGGER AS $$
BEGIN
    -- Update the last_message_at timestamp in the chat room
    UPDATE chat_rooms
    SET 
        last_message_at = NEW.created_at,
        updated_at = now()
    WHERE id = NEW.room_id;
    
    -- Also notify via pg_notify for immediate updates
    PERFORM pg_notify(
        'new_chat_message',
        json_build_object(
            'room_id', NEW.room_id,
            'message_id', NEW.id, 
            'sender_id', NEW.sender_id,
            'message', NEW.message,
            'created_at', NEW.created_at
        )::text
    );
    
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- Add a function to count unread messages for a user
CREATE OR REPLACE FUNCTION get_unread_message_count(user_id UUID)
RETURNS TABLE (
    room_id UUID,
    unread_count BIGINT
) AS $$
BEGIN
    RETURN QUERY
    SELECT 
        cm.room_id,
        COUNT(cm.id) as unread_count
    FROM 
        chat_messages cm
    JOIN 
        chat_rooms cr ON cm.room_id = cr.id
    WHERE 
        cm.read_at IS NULL AND 
        cm.sender_id != user_id AND
        (cr.requester_id = user_id OR 
         EXISTS (
             SELECT 1 
             FROM donors d 
             WHERE d.user_id = user_id AND d.user_id = cr.donor_id
         ))
    GROUP BY 
        cm.room_id;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Add a function to mark all messages in a room as read
CREATE OR REPLACE FUNCTION mark_room_messages_as_read(p_room_id UUID, p_user_id UUID)
RETURNS VOID AS $$
BEGIN
    UPDATE chat_messages
    SET read_at = now()
    WHERE 
        room_id = p_room_id AND 
        sender_id != p_user_id AND
        read_at IS NULL;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Grant necessary permissions
GRANT EXECUTE ON FUNCTION get_unread_message_count(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION mark_room_messages_as_read(UUID, UUID) TO authenticated; 