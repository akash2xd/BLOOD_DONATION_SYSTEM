-- Direct SQL fix for scheduled_donations table structure
-- Run this in your Supabase SQL Editor to fix the composite_id and facility_id issues

-- Step 1: Add facility_id and facility_type columns if they don't exist
ALTER TABLE public.scheduled_donations 
ADD COLUMN IF NOT EXISTS facility_id UUID,
ADD COLUMN IF NOT EXISTS facility_type TEXT;

-- Step 2: Update existing records to populate facility_id and facility_type 
UPDATE public.scheduled_donations
SET 
  facility_id = COALESCE(blood_bank_id, hospital_id),
  facility_type = CASE 
    WHEN blood_bank_id IS NOT NULL THEN 'blood_bank'
    WHEN hospital_id IS NOT NULL THEN 'hospital'
    ELSE NULL
  END
WHERE facility_id IS NULL OR facility_type IS NULL;

-- Step 3: Check if composite_id exists and drop it if it does
DO $$
BEGIN
  IF EXISTS (
    SELECT FROM information_schema.columns 
    WHERE table_schema = 'public' 
    AND table_name = 'scheduled_donations' 
    AND column_name = 'composite_id'
  ) THEN
    ALTER TABLE public.scheduled_donations DROP COLUMN composite_id;
  END IF;
END $$;

-- Step 4: Add the composite_id column with the correct definition
ALTER TABLE public.scheduled_donations
ADD COLUMN composite_id TEXT GENERATED ALWAYS AS 
  (donor_id::text || '_' || COALESCE(facility_id::text, '') || '_' || COALESCE(scheduled_date::text, '')) STORED;

-- Step 5: Add a unique constraint on composite_id (ignore errors if it fails)
DO $$
BEGIN
  BEGIN
    ALTER TABLE public.scheduled_donations
    ADD CONSTRAINT scheduled_donations_composite_id_key UNIQUE (composite_id);
  EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'Could not add unique constraint to composite_id: %', SQLERRM;
  END;
END $$;

-- Step 6: Replace the schedule_donation function with proper implementation
CREATE OR REPLACE FUNCTION schedule_donation(
  p_donor_id UUID,
  p_facility_id UUID,
  p_facility_type TEXT,
  p_slot_id UUID,
  p_scheduled_date DATE,
  p_scheduled_time TEXT,
  p_notes TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  v_donation_id UUID;
  v_slot_available BOOLEAN;
  v_current_booked INTEGER;
  v_capacity INTEGER;
BEGIN
  -- Check if slot is available
  IF p_facility_type = 'hospital' THEN
    SELECT 
      capacity, 
      COALESCE(booked_count, 0),
      (capacity > COALESCE(booked_count, 0))
    INTO 
      v_capacity,
      v_current_booked,
      v_slot_available
    FROM hospital_donation_slots
    WHERE id = p_slot_id;
  ELSIF p_facility_type = 'blood_bank' THEN
    SELECT 
      capacity, 
      COALESCE(booked_count, 0),
      (capacity > COALESCE(booked_count, 0))
    INTO 
      v_capacity,
      v_current_booked,
      v_slot_available
    FROM blood_bank_slots
    WHERE id = p_slot_id;
  ELSE
    RAISE EXCEPTION 'Invalid facility type: %', p_facility_type;
  END IF;
  
  -- If no slot available, throw error
  IF NOT v_slot_available THEN
    RAISE EXCEPTION 'No available slots for this time slot';
  END IF;

  -- Insert the scheduled donation with proper column mapping
  IF p_facility_type = 'hospital' THEN
    INSERT INTO scheduled_donations (
      donor_id,
      hospital_id,
      facility_id,
      facility_type,
      slot_id,
      scheduled_date,
      scheduled_time,
      status,
      notes
    ) VALUES (
      p_donor_id,
      p_facility_id,
      p_facility_id,
      p_facility_type,
      p_slot_id,
      p_scheduled_date,
      p_scheduled_time,
      'scheduled',
      p_notes
    )
    RETURNING id INTO v_donation_id;
  ELSE
    INSERT INTO scheduled_donations (
      donor_id,
      blood_bank_id,
      facility_id,
      facility_type,
      slot_id,
      scheduled_date,
      scheduled_time,
      status,
      notes
    ) VALUES (
      p_donor_id,
      p_facility_id,
      p_facility_id,
      p_facility_type,
      p_slot_id,
      p_scheduled_date,
      p_scheduled_time,
      'scheduled',
      p_notes
    )
    RETURNING id INTO v_donation_id;
  END IF;

  -- Update slot booking count
  IF p_facility_type = 'hospital' THEN
    UPDATE hospital_donation_slots
    SET booked_count = COALESCE(booked_count, 0) + 1
    WHERE id = p_slot_id;
  ELSIF p_facility_type = 'blood_bank' THEN
    UPDATE blood_bank_slots
    SET booked_count = COALESCE(booked_count, 0) + 1
    WHERE id = p_slot_id;
  END IF;
  
  RETURN v_donation_id;
END;
$$;

GRANT EXECUTE ON FUNCTION schedule_donation(UUID, UUID, TEXT, UUID, DATE, TEXT, TEXT) TO authenticated; 