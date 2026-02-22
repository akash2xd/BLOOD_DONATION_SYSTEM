-- Fix emergency_requests table by ensuring the contact_number column exists
-- and making it NOT NULL with proper defaults

-- First, let's try to add the column if it doesn't exist
DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 
        FROM information_schema.columns 
        WHERE table_schema = 'public' 
        AND table_name = 'emergency_requests' 
        AND column_name = 'contact_number'
    ) THEN
        ALTER TABLE public.emergency_requests 
        ADD COLUMN contact_number TEXT DEFAULT '';
    END IF;
END;
$$;

-- Now let's make sure all existing rows have a value
UPDATE public.emergency_requests
SET contact_number = 'Unknown'
WHERE contact_number IS NULL OR contact_number = '';

-- Make the column NOT NULL
ALTER TABLE public.emergency_requests 
ALTER COLUMN contact_number SET NOT NULL;

-- Add a validation check for proper phone numbers
ALTER TABLE public.emergency_requests 
ADD CONSTRAINT emergency_requests_contact_number_check
CHECK (contact_number ~ '^\+?[0-9\s\-\(\)]{8,20}$');

-- Update RLS policies to ensure they include all columns
DROP POLICY IF EXISTS "Users can insert their own emergency requests" ON emergency_requests;
CREATE POLICY "Users can insert their own emergency requests"
    ON emergency_requests FOR INSERT
    TO authenticated
    WITH CHECK (auth.uid() = user_id);

-- Add to supabase_realtime for better real-time updates
ALTER PUBLICATION supabase_realtime ADD TABLE emergency_requests; 