-- Add status column to chat_rooms table which is missing and causing errors

-- Check if the table exists before attempting to modify it
DO $$
BEGIN
    -- First check if the chat_rooms table exists
    IF EXISTS (SELECT 1 FROM information_schema.tables WHERE table_name = 'chat_rooms') THEN
        -- Check if the status column already exists
        IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_name = 'chat_rooms' AND column_name = 'status') THEN
            -- Add the status column
            ALTER TABLE public.chat_rooms ADD COLUMN status TEXT DEFAULT 'active';
            
            -- Add a check constraint to ensure only valid status values are used
            ALTER TABLE public.chat_rooms ADD CONSTRAINT chat_rooms_status_check 
            CHECK (status IN ('active', 'archived', 'blocked'));
            
            -- Create index on status field for faster queries
            CREATE INDEX IF NOT EXISTS idx_chat_rooms_status ON public.chat_rooms(status);
            
            -- Update any existing records to have the default status
            UPDATE public.chat_rooms SET status = 'active' WHERE status IS NULL;
            
            RAISE NOTICE 'Successfully added status column to chat_rooms table';
        ELSE
            RAISE NOTICE 'Status column already exists in chat_rooms table';
        END IF;
    ELSE
        RAISE NOTICE 'Chat_rooms table does not exist, creating it with status column';
        
        -- Create the chat_rooms table with all necessary columns including status
        CREATE TABLE IF NOT EXISTS public.chat_rooms (
            id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
            donor_id UUID NOT NULL,
            requester_id UUID NOT NULL,
            request_id UUID,
            status TEXT DEFAULT 'active' CHECK (status IN ('active', 'archived', 'blocked')),
            created_at TIMESTAMP WITH TIME ZONE DEFAULT now(),
            updated_at TIMESTAMP WITH TIME ZONE DEFAULT now(),
            last_message_at TIMESTAMP WITH TIME ZONE DEFAULT now()
        );
        
        -- Create appropriate indices
        CREATE INDEX IF NOT EXISTS idx_chat_rooms_donor_id ON public.chat_rooms(donor_id);
        CREATE INDEX IF NOT EXISTS idx_chat_rooms_requester_id ON public.chat_rooms(requester_id);
        CREATE INDEX IF NOT EXISTS idx_chat_rooms_request_id ON public.chat_rooms(request_id);
        CREATE INDEX IF NOT EXISTS idx_chat_rooms_status ON public.chat_rooms(status);
        CREATE INDEX IF NOT EXISTS idx_chat_rooms_last_message_at ON public.chat_rooms(last_message_at);
        
        -- Enable row level security on the new table
        ALTER TABLE public.chat_rooms ENABLE ROW LEVEL SECURITY;
        
        -- Create basic policies for the new table
        CREATE POLICY "Users can view their own chat rooms"
        ON public.chat_rooms
        FOR SELECT
        TO authenticated
        USING (
            auth.uid() = requester_id OR 
            EXISTS (
                SELECT 1 FROM donors 
                WHERE donors.user_id = auth.uid() AND
                (donors.user_id = chat_rooms.donor_id)
            )
        );
        
        CREATE POLICY "Users can insert chat rooms"
        ON public.chat_rooms
        FOR INSERT
        TO authenticated
        WITH CHECK (
            auth.uid() = requester_id OR 
            EXISTS (
                SELECT 1 FROM donors 
                WHERE donors.user_id = auth.uid() AND
                (donors.user_id = chat_rooms.donor_id)
            )
        );
    END IF;
END $$; 