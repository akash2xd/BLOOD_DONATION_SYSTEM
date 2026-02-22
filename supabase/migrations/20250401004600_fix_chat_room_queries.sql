-- Fix and optimize chat room queries with indices and validation

-- First ensure chat_rooms table exists and has the correct structure
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM information_schema.tables WHERE table_name = 'chat_rooms') THEN
        RAISE NOTICE 'chat_rooms table does not exist, creating it';
        
        -- Create chat_rooms table with the proper structure
        CREATE TABLE public.chat_rooms (
            id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
            donor_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
            requester_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
            request_id UUID REFERENCES public.emergency_requests(id) ON DELETE SET NULL,
            status TEXT DEFAULT 'active' CHECK (status IN ('active', 'archived', 'blocked')),
            created_at TIMESTAMP WITH TIME ZONE DEFAULT now(),
            updated_at TIMESTAMP WITH TIME ZONE DEFAULT now(),
            last_message_at TIMESTAMP WITH TIME ZONE DEFAULT now()
        );
        
        -- Enable RLS
        ALTER TABLE public.chat_rooms ENABLE ROW LEVEL SECURITY;
        
        -- Create policies
        CREATE POLICY "Users can view their own chat rooms"
        ON chat_rooms
        FOR SELECT
        TO authenticated
        USING (
            auth.uid() = requester_id OR 
            auth.uid() = donor_id
        );
        
        CREATE POLICY "Users can insert chat rooms"
        ON chat_rooms
        FOR INSERT
        TO authenticated
        WITH CHECK (
            auth.uid() = requester_id OR 
            auth.uid() = donor_id
        );
    END IF;
END $$;

-- Now ensure chat_messages table exists with correct structure
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM information_schema.tables WHERE table_name = 'chat_messages') THEN
        RAISE NOTICE 'chat_messages table does not exist, creating it';
        
        -- Create chat_messages table
        CREATE TABLE public.chat_messages (
            id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
            room_id UUID NOT NULL REFERENCES public.chat_rooms(id) ON DELETE CASCADE,
            sender_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
            message TEXT NOT NULL,
            created_at TIMESTAMP WITH TIME ZONE DEFAULT now(),
            read_at TIMESTAMP WITH TIME ZONE
        );
        
        -- Enable RLS
        ALTER TABLE public.chat_messages ENABLE ROW LEVEL SECURITY;
        
        -- Create policies
        CREATE POLICY "Users can view messages in their chat rooms"
        ON chat_messages
        FOR SELECT
        TO authenticated
        USING (
            EXISTS (
                SELECT 1 FROM chat_rooms
                WHERE chat_rooms.id = chat_messages.room_id
                AND (
                    chat_rooms.requester_id = auth.uid() OR
                    chat_rooms.donor_id = auth.uid()
                )
            )
        );
        
        CREATE POLICY "Users can insert messages in their chat rooms"
        ON chat_messages
        FOR INSERT
        TO authenticated
        WITH CHECK (
            sender_id = auth.uid() AND
            EXISTS (
                SELECT 1 FROM chat_rooms
                WHERE chat_rooms.id = chat_messages.room_id
                AND (
                    chat_rooms.requester_id = auth.uid() OR
                    chat_rooms.donor_id = auth.uid()
                )
            )
        );
    END IF;
END $$;

-- Create or update functions for chat functionality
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

-- Create or update function to update chat room timestamp
CREATE OR REPLACE FUNCTION update_chat_room_timestamp()
RETURNS TRIGGER AS $$
BEGIN
    UPDATE chat_rooms
    SET 
        last_message_at = NEW.created_at,
        updated_at = now()
    WHERE id = NEW.room_id;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- Create trigger for updating chat room timestamp if it doesn't exist
DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_trigger 
        WHERE tgname = 'update_chat_room_last_message' 
        AND tgrelid = 'chat_messages'::regclass
    ) THEN
        CREATE TRIGGER update_chat_room_last_message
        AFTER INSERT ON chat_messages
        FOR EACH ROW
        EXECUTE FUNCTION update_chat_room_timestamp();
    END IF;
END $$;

-- Create composite indices to optimize the queries we're using
DO $$
BEGIN
    -- For the first query: donor_id = X AND requester_id = Y
    IF NOT EXISTS (
        SELECT 1 FROM pg_indexes 
        WHERE indexname = 'idx_chat_rooms_donor_requester'
    ) THEN
        CREATE INDEX idx_chat_rooms_donor_requester ON chat_rooms(donor_id, requester_id);
    END IF;
    
    -- For the second query: donor_id = Y AND requester_id = X
    IF NOT EXISTS (
        SELECT 1 FROM pg_indexes 
        WHERE indexname = 'idx_chat_rooms_requester_donor'
    ) THEN
        CREATE INDEX idx_chat_rooms_requester_donor ON chat_rooms(requester_id, donor_id);
    END IF;
    
    -- For fetching messages from a room
    IF NOT EXISTS (
        SELECT 1 FROM pg_indexes 
        WHERE indexname = 'idx_chat_messages_room_created'
    ) THEN
        CREATE INDEX idx_chat_messages_room_created ON chat_messages(room_id, created_at);
    END IF;
END $$;

-- Grant necessary permissions
GRANT EXECUTE ON FUNCTION mark_room_messages_as_read(UUID, UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION update_chat_room_timestamp() TO authenticated; 