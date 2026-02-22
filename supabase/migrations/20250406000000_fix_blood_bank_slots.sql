-- Fix RLS policies for blood_bank_slots and update table structure

-- First, drop existing policies
DROP POLICY IF EXISTS "Blood banks can manage their own slots" ON public.blood_bank_slots;
DROP POLICY IF EXISTS "Anyone can view blood bank slots" ON public.blood_bank_slots;

-- Add day_of_week as text column if it doesn't exist
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT FROM information_schema.columns 
    WHERE table_schema = 'public' 
    AND table_name = 'blood_bank_slots' 
    AND column_name = 'day_of_week_text'
  ) THEN
    ALTER TABLE public.blood_bank_slots 
    ADD COLUMN day_of_week_text TEXT;
    
    -- Update the day_of_week_text based on the numeric value
    UPDATE public.blood_bank_slots
    SET day_of_week_text = CASE
      WHEN day_of_week = 0 THEN 'Sunday'
      WHEN day_of_week = 1 THEN 'Monday'
      WHEN day_of_week = 2 THEN 'Tuesday'
      WHEN day_of_week = 3 THEN 'Wednesday'
      WHEN day_of_week = 4 THEN 'Thursday'
      WHEN day_of_week = 5 THEN 'Friday'
      WHEN day_of_week = 6 THEN 'Saturday'
    END;
  END IF;
END
$$;

-- Rename capacity field if it doesn't match hospital_donation_slots
DO $$
BEGIN
  IF EXISTS (
    SELECT FROM information_schema.columns 
    WHERE table_schema = 'public' 
    AND table_name = 'blood_bank_slots' 
    AND column_name = 'max_donors_per_slot'
  ) AND NOT EXISTS (
    SELECT FROM information_schema.columns 
    WHERE table_schema = 'public' 
    AND table_name = 'blood_bank_slots' 
    AND column_name = 'capacity'
  ) THEN
    ALTER TABLE public.blood_bank_slots 
    ADD COLUMN capacity INTEGER;
    
    -- Copy data from max_donors_per_slot to capacity
    UPDATE public.blood_bank_slots
    SET capacity = max_donors_per_slot;
  END IF;
END
$$;

-- Create new RLS policies
CREATE POLICY "Blood banks can manage their own slots" 
ON public.blood_bank_slots
FOR ALL 
TO authenticated
USING (
  EXISTS (
    SELECT 1 FROM blood_banks
    WHERE blood_banks.id = blood_bank_id
    AND blood_banks.user_id = auth.uid()
  )
)
WITH CHECK (
  EXISTS (
    SELECT 1 FROM blood_banks
    WHERE blood_banks.id = blood_bank_id
    AND blood_banks.user_id = auth.uid()
  )
);

CREATE POLICY "Anyone can view blood bank slots" 
ON public.blood_bank_slots
FOR SELECT 
TO authenticated 
USING (true);

-- Add to realtime publication to ensure real-time updates
DROP PUBLICATION IF EXISTS supabase_realtime;
CREATE PUBLICATION supabase_realtime FOR TABLE
  blood_donations,
  blood_requests,
  donors,
  emergency_requests,
  hospital_donation_slots,
  hospital_donations,
  hospitals,
  user_profiles,
  blood_bank_slots,
  blood_banks;
  
-- Refresh the schema cache
NOTIFY pgrst, 'reload schema'; 