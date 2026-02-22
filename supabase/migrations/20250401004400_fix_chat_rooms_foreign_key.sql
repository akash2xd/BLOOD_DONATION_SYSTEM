-- Fix the foreign key constraint in chat_rooms table
-- Currently, the donor_id references donors.id, but it should reference auth.users.id

-- First, make sure the chat_rooms table exists
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM information_schema.tables WHERE table_name = 'chat_rooms') THEN
        RAISE NOTICE 'chat_rooms table does not exist, skipping foreign key fix';
        RETURN;
    END IF;
END $$;

-- Now fix the foreign key constraint
DO $$
BEGIN
    -- Drop the existing constraint if it exists
    IF EXISTS (
        SELECT 1 FROM information_schema.table_constraints
        WHERE constraint_name = 'chat_rooms_donor_id_fkey'
        AND table_name = 'chat_rooms'
    ) THEN
        ALTER TABLE chat_rooms DROP CONSTRAINT chat_rooms_donor_id_fkey;
        
        -- Add the correct constraint referencing auth.users.id
        ALTER TABLE chat_rooms ADD CONSTRAINT chat_rooms_donor_id_fkey
        FOREIGN KEY (donor_id) REFERENCES auth.users(id) ON DELETE CASCADE;
        
        RAISE NOTICE 'Fixed donor_id foreign key constraint in chat_rooms table';
    ELSE
        RAISE NOTICE 'chat_rooms_donor_id_fkey constraint not found, no action needed';
    END IF;
END $$; 