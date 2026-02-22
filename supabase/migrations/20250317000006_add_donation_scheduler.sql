-- First create the donation_schedules table before trying to drop policies
CREATE TABLE IF NOT EXISTS public.donation_schedules (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    donor_id UUID REFERENCES public.donors(id) NOT NULL,
    blood_bank_id UUID REFERENCES public.blood_banks(id) NOT NULL,
    scheduled_date TIMESTAMP WITH TIME ZONE NOT NULL,
    status TEXT DEFAULT 'scheduled' CHECK (status IN ('scheduled', 'completed', 'cancelled')),
    notes TEXT,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT now(),
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT now()
);

-- Now drop policies if they exist (this won't fail since the table exists)
DROP POLICY IF EXISTS "Users can create donation schedules" ON public.donation_schedules;
DROP POLICY IF EXISTS "Users can view their donation schedules" ON public.donation_schedules;
DROP POLICY IF EXISTS "Users can update their donation schedules" ON public.donation_schedules;
DROP POLICY IF EXISTS "Blood banks can view all donation schedules" ON public.donation_schedules;

-- Enable RLS
ALTER TABLE public.donation_schedules ENABLE ROW LEVEL SECURITY;

-- Create policies for donation schedules
CREATE POLICY "Users can create donation schedules"
ON public.donation_schedules
FOR INSERT
TO authenticated
WITH CHECK (
    EXISTS (
        SELECT 1 FROM donors
        WHERE donors.id = donation_schedules.donor_id
        AND donors.user_id = auth.uid()
    )
);

CREATE POLICY "Users can view their donation schedules"
ON public.donation_schedules
FOR SELECT
TO authenticated
USING (
    EXISTS (
        SELECT 1 FROM donors
        WHERE donors.id = donation_schedules.donor_id
        AND donors.user_id = auth.uid()
    )
);

CREATE POLICY "Users can update their donation schedules"
ON public.donation_schedules
FOR UPDATE
TO authenticated
USING (
    EXISTS (
        SELECT 1 FROM donors
        WHERE donors.id = donation_schedules.donor_id
        AND donors.user_id = auth.uid()
    )
)
WITH CHECK (
    EXISTS (
        SELECT 1 FROM donors
        WHERE donors.id = donation_schedules.donor_id
        AND donors.user_id = auth.uid()
    )
);

CREATE POLICY "Blood banks can view all donation schedules"
ON public.donation_schedules
FOR SELECT
TO authenticated
USING (
    -- This would need to be expanded with proper blood bank user authentication
    -- For now, this is a placeholder
    true
);

-- Create indices
CREATE INDEX IF NOT EXISTS idx_donation_schedules_donor_id ON public.donation_schedules(donor_id);
CREATE INDEX IF NOT EXISTS idx_donation_schedules_blood_bank_id ON public.donation_schedules(blood_bank_id);
CREATE INDEX IF NOT EXISTS idx_donation_schedules_scheduled_date ON public.donation_schedules(scheduled_date);
CREATE INDEX IF NOT EXISTS idx_donation_schedules_status ON public.donation_schedules(status); 