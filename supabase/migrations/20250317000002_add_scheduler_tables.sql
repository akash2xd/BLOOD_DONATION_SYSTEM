-- Create scheduler tables
CREATE TABLE IF NOT EXISTS public.scheduled_donations (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    donor_id UUID REFERENCES public.donors(id) ON DELETE CASCADE,
    blood_bank_id UUID REFERENCES public.blood_banks(id) ON DELETE CASCADE,
    scheduled_date TIMESTAMP WITH TIME ZONE NOT NULL,
    status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'confirmed', 'completed', 'cancelled')),
    notes TEXT,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT NOW(),
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT NOW(),
    CONSTRAINT valid_scheduled_date CHECK (scheduled_date > NOW())
);

-- Create blood bank availability slots table
CREATE TABLE IF NOT EXISTS public.blood_bank_slots (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    blood_bank_id UUID REFERENCES public.blood_banks(id) ON DELETE CASCADE,
    day_of_week INTEGER NOT NULL CHECK (day_of_week BETWEEN 0 AND 6),
    start_time TIME NOT NULL,
    end_time TIME NOT NULL,
    max_donors_per_slot INTEGER NOT NULL DEFAULT 5,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT NOW(),
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT NOW(),
    CONSTRAINT valid_time_range CHECK (start_time < end_time)
);

-- Create RLS policies
ALTER TABLE public.scheduled_donations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.blood_bank_slots ENABLE ROW LEVEL SECURITY;

-- Drop existing policies if they exist
DROP POLICY IF EXISTS "Donors can view their own scheduled donations" ON public.scheduled_donations;
DROP POLICY IF EXISTS "Blood banks can view scheduled donations for their bank" ON public.scheduled_donations;
DROP POLICY IF EXISTS "Donors can create scheduled donations" ON public.scheduled_donations;
DROP POLICY IF EXISTS "Blood banks can update scheduled donations" ON public.scheduled_donations;
DROP POLICY IF EXISTS "Blood banks can manage their own slots" ON public.blood_bank_slots;

-- Policies for scheduled_donations
CREATE POLICY "Donors can view their own scheduled donations"
    ON public.scheduled_donations
    FOR SELECT
    USING (auth.uid() = donor_id);

CREATE POLICY "Blood banks can view scheduled donations for their bank"
    ON public.scheduled_donations
    FOR SELECT
    USING (auth.uid() IN (SELECT user_id FROM public.blood_banks WHERE id = blood_bank_id));

CREATE POLICY "Donors can create scheduled donations"
    ON public.scheduled_donations
    FOR INSERT
    WITH CHECK (auth.uid() = donor_id);

CREATE POLICY "Blood banks can update scheduled donations"
    ON public.scheduled_donations
    FOR UPDATE
    USING (auth.uid() IN (SELECT user_id FROM public.blood_banks WHERE id = blood_bank_id));

-- Policies for blood_bank_slots
CREATE POLICY "Blood banks can manage their own slots"
    ON public.blood_bank_slots
    FOR ALL
    USING (auth.uid() IN (SELECT user_id FROM public.blood_banks WHERE id = blood_bank_id));

-- Create function to check slot availability
CREATE OR REPLACE FUNCTION public.check_slot_availability(
    p_blood_bank_id UUID,
    p_scheduled_date TIMESTAMP WITH TIME ZONE
)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
    v_day_of_week INTEGER;
    v_slot_count INTEGER;
    v_max_donors INTEGER;
BEGIN
    -- Get day of week (0 = Sunday, 6 = Saturday)
    v_day_of_week := EXTRACT(DOW FROM p_scheduled_date);
    
    -- Get the slot count for this time
    SELECT COUNT(*), bs.max_donors_per_slot
    INTO v_slot_count, v_max_donors
    FROM public.scheduled_donations sd
    JOIN public.blood_bank_slots bs ON bs.blood_bank_id = sd.blood_bank_id
    WHERE sd.blood_bank_id = p_blood_bank_id
    AND sd.scheduled_date >= p_scheduled_date
    AND sd.scheduled_date < p_scheduled_date + INTERVAL '1 hour'
    AND sd.status != 'cancelled'
    AND bs.day_of_week = v_day_of_week
    AND p_scheduled_date::TIME BETWEEN bs.start_time AND bs.end_time
    GROUP BY bs.max_donors_per_slot;
    
    -- Return true if slot is available
    RETURN COALESCE(v_slot_count, 0) < COALESCE(v_max_donors, 5);
END;
$$;

-- Create function to get available slots for a blood bank
CREATE OR REPLACE FUNCTION public.get_available_slots(
    p_blood_bank_id UUID,
    p_date DATE
)
RETURNS TABLE (
    slot_time TIME,
    available BOOLEAN
)
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
BEGIN
    RETURN QUERY
    SELECT 
        generate_series(
            bs.start_time,
            bs.end_time - INTERVAL '1 hour',
            INTERVAL '1 hour'
        )::TIME as slot_time,
        public.check_slot_availability(p_blood_bank_id, (p_date + generate_series(
            bs.start_time,
            bs.end_time - INTERVAL '1 hour',
            INTERVAL '1 hour'
        )::TIME)::TIMESTAMP WITH TIME ZONE) as available
    FROM public.blood_bank_slots bs
    WHERE bs.blood_bank_id = p_blood_bank_id
    AND bs.day_of_week = EXTRACT(DOW FROM p_date);
END;
$$; 