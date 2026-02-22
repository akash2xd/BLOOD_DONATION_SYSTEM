-- Drop existing tables and dependencies if they exist
DO $$ 
BEGIN
    -- Attempt to drop trigger only if the table exists
    IF EXISTS (SELECT 1 FROM information_schema.tables WHERE table_name = 'chat_messages') THEN
        EXECUTE 'DROP TRIGGER IF EXISTS update_chat_room_last_message ON public.chat_messages';
    END IF;
    
    -- Drop tables if they exist
    DROP TABLE IF EXISTS public.chat_messages CASCADE;
    DROP TABLE IF EXISTS public.chat_rooms CASCADE;
    
    -- Drop function if it exists
    DROP FUNCTION IF EXISTS public.update_chat_room_timestamp CASCADE;
END $$;

-- Create chat_rooms table
CREATE TABLE public.chat_rooms (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  donor_id uuid REFERENCES donors(id) NOT NULL,
  requester_id uuid REFERENCES auth.users(id) NOT NULL,
  request_id uuid REFERENCES emergency_requests(id),
  created_at timestamptz DEFAULT now(),
  updated_at timestamptz DEFAULT now(),
  last_message_at timestamptz DEFAULT now(),
  status text DEFAULT 'active',
  CONSTRAINT unique_donor_requester_request UNIQUE(donor_id, requester_id, request_id)
);

-- Create chat_messages table
CREATE TABLE public.chat_messages (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  room_id uuid REFERENCES chat_rooms(id) NOT NULL,
  sender_id uuid REFERENCES auth.users(id) NOT NULL,
  message text NOT NULL,
  created_at timestamptz DEFAULT now(),
  read_at timestamptz,
  type text DEFAULT 'text'
);

-- Enable RLS
ALTER TABLE chat_rooms ENABLE ROW LEVEL SECURITY;
ALTER TABLE chat_messages ENABLE ROW LEVEL SECURITY;

-- Policies for chat_rooms
CREATE POLICY "Users can view their chat rooms"
  ON chat_rooms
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
  ON chat_rooms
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

-- Policies for chat_messages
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
        EXISTS (
          SELECT 1 FROM donors
          WHERE donors.id = chat_rooms.donor_id
          AND donors.user_id = auth.uid()
        )
      )
    )
  );

CREATE POLICY "Users can send messages in their chat rooms"
  ON chat_messages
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

-- Create function to update chat room last_message_at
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
CREATE TRIGGER update_chat_room_last_message
  AFTER INSERT ON chat_messages
  FOR EACH ROW
  EXECUTE FUNCTION update_chat_room_timestamp();

-- Create indexes
CREATE INDEX idx_chat_messages_room_id ON chat_messages(room_id);
CREATE INDEX idx_chat_rooms_donor_id ON chat_rooms(donor_id);
CREATE INDEX idx_chat_rooms_requester_id ON chat_rooms(requester_id);
CREATE INDEX idx_chat_rooms_request_id ON chat_rooms(request_id);
CREATE INDEX idx_chat_messages_created_at ON chat_messages(created_at);
CREATE INDEX idx_chat_rooms_last_message_at ON chat_rooms(last_message_at); 