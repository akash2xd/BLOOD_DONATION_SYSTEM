-- Update the chat room policies to match the new foreign key relationship
-- Now the donor_id in chat_rooms points to auth.users.id instead of donors.id

-- First, make sure the chat_rooms table exists
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM information_schema.tables WHERE table_name = 'chat_rooms') THEN
        RAISE NOTICE 'chat_rooms table does not exist, skipping policy updates';
        RETURN;
    END IF;
END $$;

-- Update the view policy
DROP POLICY IF EXISTS "Users can view their own chat rooms" ON chat_rooms;
CREATE POLICY "Users can view their own chat rooms"
ON chat_rooms
FOR SELECT
TO authenticated
USING (
    auth.uid() = requester_id OR 
    auth.uid() = donor_id
);

-- Update the insert policy
DROP POLICY IF EXISTS "Users can insert chat rooms" ON chat_rooms;
CREATE POLICY "Users can insert chat rooms"
ON chat_rooms
FOR INSERT
TO authenticated
WITH CHECK (
    auth.uid() = requester_id OR 
    auth.uid() = donor_id
);

-- Also update the message policies
DROP POLICY IF EXISTS "Users can view messages in their chat rooms" ON chat_messages;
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

DROP POLICY IF EXISTS "Users can insert messages in their chat rooms" ON chat_messages;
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