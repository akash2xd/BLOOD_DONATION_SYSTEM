-- Add 'handled' column to notifications table if it doesn't exist
DO $$ 
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_name = 'notifications' 
        AND column_name = 'handled'
    ) THEN
        ALTER TABLE public.notifications ADD COLUMN handled BOOLEAN DEFAULT false;
    END IF;
END $$; 