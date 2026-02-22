-- Ensure that the donor_responses table has the required columns
DO $$ 
BEGIN
    -- Add accepted_at column if it doesn't exist
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_name = 'donor_responses' 
        AND column_name = 'accepted_at'
    ) THEN
        ALTER TABLE public.donor_responses ADD COLUMN accepted_at TIMESTAMP WITH TIME ZONE;
    END IF;

    -- Add rejected_at column if it doesn't exist
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_name = 'donor_responses' 
        AND column_name = 'rejected_at'
    ) THEN
        ALTER TABLE public.donor_responses ADD COLUMN rejected_at TIMESTAMP WITH TIME ZONE;
    END IF;

    -- Add status column type check if it doesn't exist
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.constraint_column_usage 
        WHERE table_name = 'donor_responses' 
        AND constraint_name = 'donor_responses_status_check'
    ) THEN
        ALTER TABLE public.donor_responses ADD CONSTRAINT donor_responses_status_check 
        CHECK (status IN ('pending', 'accepted', 'rejected'));
    END IF;
END $$; 