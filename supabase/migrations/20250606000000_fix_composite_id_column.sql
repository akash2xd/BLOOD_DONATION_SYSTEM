-- Fix the missing facility_id issue in scheduled_donations table

-- First check if we need to add a facility_id column
DO $$
BEGIN
  -- Check if facility_id exists
  IF NOT EXISTS (
    SELECT FROM information_schema.columns 
    WHERE table_schema = 'public' 
    AND table_name = 'scheduled_donations' 
    AND column_name = 'facility_id'
  ) THEN
    -- Add facility_id column
    ALTER TABLE public.scheduled_donations
    ADD COLUMN facility_id UUID;
    
    -- Update existing records to set facility_id based on blood_bank_id or hospital_id
    UPDATE public.scheduled_donations
    SET facility_id = COALESCE(blood_bank_id, hospital_id);
    
    -- Add facility_type column if it doesn't exist
    IF NOT EXISTS (
      SELECT FROM information_schema.columns 
      WHERE table_schema = 'public' 
      AND table_name = 'scheduled_donations' 
      AND column_name = 'facility_type'
    ) THEN
      ALTER TABLE public.scheduled_donations
      ADD COLUMN facility_type TEXT;
      
      -- Set facility_type based on which ID is not null
      UPDATE public.scheduled_donations
      SET facility_type = CASE 
        WHEN blood_bank_id IS NOT NULL THEN 'blood_bank'
        WHEN hospital_id IS NOT NULL THEN 'hospital'
        ELSE NULL
      END;
    END IF;
  END IF;
END $$;

-- Now add the composite_id, safely handling the case if it already exists
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT FROM information_schema.columns 
    WHERE table_schema = 'public' 
    AND table_name = 'scheduled_donations' 
    AND column_name = 'composite_id'
  ) THEN
    -- Use COALESCE to handle facility_id if it might be NULL in some records
    ALTER TABLE public.scheduled_donations
    ADD COLUMN composite_id TEXT GENERATED ALWAYS AS 
      (donor_id::text || '_' || COALESCE(facility_id::text, '') || '_' || scheduled_date::text) STORED;

    -- Add a unique constraint on composite_id
    BEGIN
      ALTER TABLE public.scheduled_donations
      ADD CONSTRAINT scheduled_donations_composite_id_key UNIQUE (composite_id);
    EXCEPTION WHEN OTHERS THEN
      RAISE NOTICE 'Could not add unique constraint to composite_id: %', SQLERRM;
    END;
  END IF;
END $$;

-- Update the schedule_donation function to handle both facility structures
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