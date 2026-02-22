-- Drop existing tables if they exist
DROP TABLE IF EXISTS public.chat_messages CASCADE;
DROP TABLE IF EXISTS public.chat_rooms CASCADE;
DROP FUNCTION IF EXISTS public.update_chat_room_timestamp CASCADE;

-- Create chat_rooms table
CREATE TABLE public.chat_rooms (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    donor_id UUID NOT NULL,
    requester_id UUID NOT NULL,
    request_id UUID,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT now(),
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT now(),
    last_message_at TIMESTAMP WITH TIME ZONE DEFAULT now()
);

-- Add foreign key constraints separately to avoid syntax errors
ALTER TABLE public.chat_rooms 
ADD CONSTRAINT chat_rooms_donor_id_fkey 
FOREIGN KEY (donor_id) REFERENCES public.donors(id);

ALTER TABLE public.chat_rooms 
ADD CONSTRAINT chat_rooms_requester_id_fkey 
FOREIGN KEY (requester_id) REFERENCES auth.users(id);

ALTER TABLE public.chat_rooms 
ADD CONSTRAINT chat_rooms_request_id_fkey 
FOREIGN KEY (request_id) REFERENCES public.emergency_requests(id);

-- Add a unique constraint for donor, requester, and request combinations
ALTER TABLE public.chat_rooms 
ADD CONSTRAINT unique_chat_room UNIQUE (donor_id, requester_id);

-- Create chat_messages table
CREATE TABLE public.chat_messages (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    room_id UUID NOT NULL,
    sender_id UUID NOT NULL,
    message TEXT NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT now(),
    read_at TIMESTAMP WITH TIME ZONE
);

-- Add foreign key constraints separately
ALTER TABLE public.chat_messages 
ADD CONSTRAINT chat_messages_room_id_fkey 
FOREIGN KEY (room_id) REFERENCES public.chat_rooms(id);

ALTER TABLE public.chat_messages 
ADD CONSTRAINT chat_messages_sender_id_fkey 
FOREIGN KEY (sender_id) REFERENCES auth.users(id);

-- Enable RLS
ALTER TABLE public.chat_rooms ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.chat_messages ENABLE ROW LEVEL SECURITY;

-- Create policies for chat_rooms
DROP POLICY IF EXISTS "Users can view their own chat rooms" ON public.chat_rooms;
CREATE POLICY "Users can view their own chat rooms"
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

DROP POLICY IF EXISTS "Users can insert chat rooms" ON public.chat_rooms;
CREATE POLICY "Users can insert chat rooms"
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

-- Create policies for chat_messages
DROP POLICY IF EXISTS "Users can view messages in their chat rooms" ON public.chat_messages;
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

DROP POLICY IF EXISTS "Users can insert messages in their chat rooms" ON public.chat_messages;
CREATE POLICY "Users can insert messages in their chat rooms"
ON public.chat_messages
FOR INSERT
TO authenticated
WITH CHECK (
    sender_id = auth.uid() AND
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

-- Create function to update chat room timestamp
DROP FUNCTION IF EXISTS public.update_chat_room_timestamp();
CREATE FUNCTION public.update_chat_room_timestamp()
RETURNS TRIGGER AS $$
BEGIN
    UPDATE chat_rooms
    SET last_message_at = NEW.created_at
    WHERE id = NEW.room_id;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- Create trigger for updating chat room timestamp
DROP TRIGGER IF EXISTS update_chat_room_last_message ON public.chat_messages;
CREATE TRIGGER update_chat_room_last_message
AFTER INSERT ON public.chat_messages
FOR EACH ROW
EXECUTE FUNCTION public.update_chat_room_timestamp();

-- Create indices
CREATE INDEX IF NOT EXISTS idx_chat_messages_room_id ON public.chat_messages(room_id);
CREATE INDEX IF NOT EXISTS idx_chat_rooms_donor_id ON public.chat_rooms(donor_id);
CREATE INDEX IF NOT EXISTS idx_chat_rooms_requester_id ON public.chat_rooms(requester_id);
CREATE INDEX IF NOT EXISTS idx_chat_rooms_request_id ON public.chat_rooms(request_id);
CREATE INDEX IF NOT EXISTS idx_chat_messages_created_at ON public.chat_messages(created_at); 