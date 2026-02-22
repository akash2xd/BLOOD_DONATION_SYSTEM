-- Add recipient_type column if it doesn't exist
DO $$ 
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_name = 'notifications' 
        AND column_name = 'recipient_type'
    ) THEN
        ALTER TABLE public.notifications ADD COLUMN recipient_type TEXT DEFAULT 'user' NOT NULL;
    END IF;
END $$;

-- Make sure all columns have appropriate constraints and defaults
DO $$ 
BEGIN
    -- Ensure user_id is NOT NULL
    IF EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_name = 'notifications' AND column_name = 'user_id'
        AND is_nullable = 'YES'
    ) THEN
        -- Add NOT NULL constraint if it's missing
        ALTER TABLE public.notifications ALTER COLUMN user_id SET NOT NULL;
    END IF;

    -- Set default values for other columns if they're nullable
    IF EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_name = 'notifications' AND column_name = 'title'
        AND is_nullable = 'YES'
    ) THEN
        -- Set NOT NULL or default value
        ALTER TABLE public.notifications ALTER COLUMN title SET DEFAULT '';
        ALTER TABLE public.notifications ALTER COLUMN title SET NOT NULL;
    END IF;

    IF EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_name = 'notifications' AND column_name = 'message'
        AND is_nullable = 'YES'
    ) THEN
        -- Set NOT NULL or default value
        ALTER TABLE public.notifications ALTER COLUMN message SET DEFAULT '';
        ALTER TABLE public.notifications ALTER COLUMN message SET NOT NULL;
    END IF;

    IF EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_name = 'notifications' AND column_name = 'type'
        AND is_nullable = 'YES'
    ) THEN
        -- Set NOT NULL or default value
        ALTER TABLE public.notifications ALTER COLUMN type SET DEFAULT 'general';
        ALTER TABLE public.notifications ALTER COLUMN type SET NOT NULL;
    END IF;

    -- Ensure recipient_type has default value and NOT NULL constraint
    IF EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_name = 'notifications' AND column_name = 'recipient_type'
    ) THEN
        -- Set default and NOT NULL
        ALTER TABLE public.notifications ALTER COLUMN recipient_type SET DEFAULT 'user';
        ALTER TABLE public.notifications ALTER COLUMN recipient_type SET NOT NULL;
    END IF;
END $$; 