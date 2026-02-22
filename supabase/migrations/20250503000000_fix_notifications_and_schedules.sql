-- Fix the recipient_type issue in notifications table
BEGIN;

-- Check if the column exists before trying to add it
DO $$ 
BEGIN
    -- Add recipient_type column if it doesn't exist
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_name = 'notifications' 
        AND column_name = 'recipient_type'
    ) THEN
        ALTER TABLE public.notifications ADD COLUMN recipient_type TEXT DEFAULT 'user';
        RAISE NOTICE 'Added recipient_type column to notifications table';
    ELSE
        RAISE NOTICE 'recipient_type column already exists in notifications table';
    END IF;
END $$;

-- Ensure RLS is enabled on notifications table
ALTER TABLE public.notifications ENABLE ROW LEVEL SECURITY;

-- Make sure policies exist for notifications table
DO $$ 
BEGIN
    -- Check and create Select policy
    IF NOT EXISTS (
        SELECT 1 FROM pg_policy 
        WHERE polrelid = 'public.notifications'::regclass 
        AND polname = 'Users can see their own notifications'
    ) THEN
        CREATE POLICY "Users can see their own notifications"
            ON public.notifications
            FOR SELECT
            TO authenticated
            USING (user_id = auth.uid());
    END IF;

    -- Check and create Insert policy
    IF NOT EXISTS (
        SELECT 1 FROM pg_policy 
        WHERE polrelid = 'public.notifications'::regclass 
        AND polname = 'System can create notifications'
    ) THEN
        CREATE POLICY "System can create notifications"
            ON public.notifications
            FOR INSERT
            TO authenticated
            WITH CHECK (true);
    END IF;

    -- Check and create Update policy
    IF NOT EXISTS (
        SELECT 1 FROM pg_policy 
        WHERE polrelid = 'public.notifications'::regclass 
        AND polname = 'Users can update their own notifications'
    ) THEN
        CREATE POLICY "Users can update their own notifications"
            ON public.notifications
            FOR UPDATE
            TO authenticated
            USING (user_id = auth.uid())
            WITH CHECK (user_id = auth.uid());
    END IF;
END $$;

-- Create indexes for better performance if they don't exist
DO $$ 
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_indexes 
        WHERE tablename = 'notifications' 
        AND indexname = 'idx_notifications_user_id'
    ) THEN
        CREATE INDEX idx_notifications_user_id ON public.notifications(user_id);
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_indexes 
        WHERE tablename = 'notifications' 
        AND indexname = 'idx_notifications_created_at_desc'
    ) THEN
        CREATE INDEX idx_notifications_created_at_desc ON public.notifications(created_at DESC);
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_indexes 
        WHERE tablename = 'notifications' 
        AND indexname = 'idx_notifications_recipient_type'
    ) THEN
        CREATE INDEX idx_notifications_recipient_type ON public.notifications(recipient_type);
    END IF;
END $$;

COMMIT; 