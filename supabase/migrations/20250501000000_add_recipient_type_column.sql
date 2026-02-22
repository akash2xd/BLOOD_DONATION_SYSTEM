-- Add recipient_type column to notifications table if it doesn't exist
DO $$ 
BEGIN
    -- Check if the column already exists
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_name = 'notifications' 
        AND column_name = 'recipient_type'
    ) THEN
        -- Add the column with a default value
        ALTER TABLE public.notifications ADD COLUMN recipient_type TEXT DEFAULT 'user';
        
        -- Add an index for faster queries
        CREATE INDEX IF NOT EXISTS idx_notifications_recipient_type 
        ON public.notifications(recipient_type);
        
        -- Comment to indicate what the column is for
        COMMENT ON COLUMN public.notifications.recipient_type IS 
        'Indicates the type of recipient (user, donor, blood_bank, requester, admin, system)';
    END IF;
END $$; 