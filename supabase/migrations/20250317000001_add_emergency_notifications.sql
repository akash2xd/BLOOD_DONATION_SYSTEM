-- Drop existing table if it exists to ensure clean state
DROP TABLE IF EXISTS public.emergency_requests CASCADE;

-- Create emergency_requests table
CREATE TABLE public.emergency_requests (
    id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL,
    user_id UUID REFERENCES auth.users(id) ON DELETE CASCADE NOT NULL,
    status TEXT NOT NULL CHECK (status IN ('pending', 'in_progress', 'fulfilled', 'cancelled')),
    latitude DOUBLE PRECISION,
    longitude DOUBLE PRECISION,
    blood_type TEXT,
    description TEXT,
    is_panic BOOLEAN DEFAULT false,
    resolved_at TIMESTAMP WITH TIME ZONE,
    chat_room_id UUID REFERENCES public.chat_rooms(id),
    accepted_donor_id UUID REFERENCES public.donors(id),
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL
);

-- Create index on accepted_donor_id
CREATE INDEX IF NOT EXISTS idx_emergency_requests_accepted_donor_id 
ON public.emergency_requests(accepted_donor_id);

-- Enable RLS
ALTER TABLE public.emergency_requests ENABLE ROW LEVEL SECURITY;

-- Drop and recreate the status check constraint
ALTER TABLE public.emergency_requests DROP CONSTRAINT IF EXISTS emergency_requests_status_check;
ALTER TABLE public.emergency_requests ADD CONSTRAINT emergency_requests_status_check 
    CHECK (status IN ('pending', 'in_progress', 'fulfilled', 'cancelled'));

-- Add accepted_donor_id column if it doesn't exist
DO $$ 
BEGIN
    IF NOT EXISTS (
        SELECT 1 
        FROM information_schema.columns 
        WHERE table_name = 'emergency_requests' 
        AND column_name = 'accepted_donor_id'
    ) THEN
        ALTER TABLE public.emergency_requests
        ADD COLUMN accepted_donor_id UUID REFERENCES public.donors(id);
    END IF;
END $$;

-- Drop existing notifications table if it exists
DROP TABLE IF EXISTS public.notifications CASCADE;

-- Create notifications table
CREATE TABLE public.notifications (
    id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL,
    user_id UUID REFERENCES auth.users(id) ON DELETE CASCADE NOT NULL,
    title TEXT NOT NULL,
    message TEXT NOT NULL,
    type TEXT NOT NULL,
    read BOOLEAN DEFAULT false,
    data JSONB,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL
);

-- Enable RLS
ALTER TABLE public.notifications ENABLE ROW LEVEL SECURITY;

-- Drop existing policies if they exist
DROP POLICY IF EXISTS "Users can view their own notifications" ON public.notifications;
DROP POLICY IF EXISTS "System can create notifications" ON public.notifications;
DROP POLICY IF EXISTS "Users can mark their notifications as read" ON public.notifications;

-- Create new policies for notifications
CREATE POLICY "Users can view their own notifications"
    ON public.notifications
    FOR SELECT
    TO authenticated
    USING (user_id = auth.uid());

CREATE POLICY "System can create notifications"
    ON public.notifications
    FOR INSERT
    TO authenticated
    WITH CHECK (true);

CREATE POLICY "Users can mark their notifications as read"
    ON public.notifications
    FOR UPDATE
    TO authenticated
    USING (user_id = auth.uid())
    WITH CHECK (user_id = auth.uid());

-- Drop existing function if it exists
DROP FUNCTION IF EXISTS public.notify_nearby_users();

-- Create function to find nearby donors and blood banks
CREATE OR REPLACE FUNCTION public.notify_nearby_users()
RETURNS TRIGGER AS $$
BEGIN
    -- Your implementation to notify nearby users based on location
    -- This is a placeholder - you'll need to implement the actual logic
    RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER; 