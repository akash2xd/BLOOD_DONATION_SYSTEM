-- Direct SQL fix for scheduled_donations table structure
-- Run this in your Supabase SQL Editor to fix the composite_id and facility_id issues

-- Step 1: Check for existing columns before attempting operations
DO $$
DECLARE
  has_blood_bank_id BOOLEAN;
  has_hospital_id BOOLEAN;
  has_facility_id BOOLEAN;
  has_facility_type BOOLEAN;
  has_composite_id BOOLEAN;
BEGIN
  -- Check which columns exist
  SELECT EXISTS (
    SELECT FROM information_schema.columns 
    WHERE table_schema = 'public' 
    AND table_name = 'scheduled_donations' 
    AND column_name = 'blood_bank_id'
  ) INTO has_blood_bank_id;
  
  SELECT EXISTS (
    SELECT FROM information_schema.columns 
    WHERE table_schema = 'public' 
    AND table_name = 'scheduled_donations' 
    AND column_name = 'hospital_id'
  ) INTO has_hospital_id;
  
  SELECT EXISTS (
    SELECT FROM information_schema.columns 
    WHERE table_schema = 'public' 
    AND table_name = 'scheduled_donations' 
    AND column_name = 'facility_id'
  ) INTO has_facility_id;
  
  SELECT EXISTS (
    SELECT FROM information_schema.columns 
    WHERE table_schema = 'public' 
    AND table_name = 'scheduled_donations' 
    AND column_name = 'facility_type'
  ) INTO has_facility_type;
  
  SELECT EXISTS (
    SELECT FROM information_schema.columns 
    WHERE table_schema = 'public' 
    AND table_name = 'scheduled_donations' 
    AND column_name = 'composite_id'
  ) INTO has_composite_id;

  -- Add facility_id and facility_type columns if they don't exist
  IF NOT has_facility_id THEN
    ALTER TABLE public.scheduled_donations ADD COLUMN facility_id UUID;
    RAISE NOTICE 'Added facility_id column';
  END IF;
  
  IF NOT has_facility_type THEN
    ALTER TABLE public.scheduled_donations ADD COLUMN facility_type TEXT;
    RAISE NOTICE 'Added facility_type column';
  END IF;
  
  -- Update facility_id and facility_type based on existing columns
  IF has_blood_bank_id AND NOT has_hospital_id THEN
    -- Only blood_bank_id exists
    UPDATE public.scheduled_donations
    SET 
      facility_id = blood_bank_id,
      facility_type = 'blood_bank'
    WHERE facility_id IS NULL OR facility_type IS NULL;
    
    RAISE NOTICE 'Updated facility data from blood_bank_id';
  ELSIF has_hospital_id AND NOT has_blood_bank_id THEN
    -- Only hospital_id exists
    UPDATE public.scheduled_donations
    SET 
      facility_id = hospital_id,
      facility_type = 'hospital'
    WHERE facility_id IS NULL OR facility_type IS NULL;
    
    RAISE NOTICE 'Updated facility data from hospital_id';
  ELSIF has_hospital_id AND has_blood_bank_id THEN
    -- Both column types exist
    UPDATE public.scheduled_donations
    SET 
      facility_id = COALESCE(blood_bank_id, hospital_id),
      facility_type = CASE 
        WHEN blood_bank_id IS NOT NULL THEN 'blood_bank'
        WHEN hospital_id IS NOT NULL THEN 'hospital'
        ELSE NULL
      END
    WHERE facility_id IS NULL OR facility_type IS NULL;
    
    RAISE NOTICE 'Updated facility data from both columns';
  END IF;
  
  -- Remove the composite_id column if it exists
  IF has_composite_id THEN
    ALTER TABLE public.scheduled_donations DROP COLUMN composite_id;
    RAISE NOTICE 'Dropped existing composite_id column';
  END IF;

  -- Create a function to simplify NULL handling in a way that's immutable
  CREATE OR REPLACE FUNCTION empty_if_null(uuid_val UUID)
  RETURNS TEXT
  LANGUAGE sql IMMUTABLE
  AS $$
    SELECT CASE WHEN uuid_val IS NULL THEN '' ELSE uuid_val::text END;
  $$;

  CREATE OR REPLACE FUNCTION empty_if_null(date_val DATE)
  RETURNS TEXT
  LANGUAGE sql IMMUTABLE
  AS $$
    SELECT CASE WHEN date_val IS NULL THEN '' ELSE date_val::text END;
  $$;

  -- Add the composite_id column with the correct definition using immutable functions
  ALTER TABLE public.scheduled_donations
  ADD COLUMN composite_id TEXT GENERATED ALWAYS AS 
    (donor_id::text || '_' || empty_if_null(facility_id) || '_' || empty_if_null(scheduled_date)) STORED;
  
  RAISE NOTICE 'Added composite_id column';
  
  -- Add a unique constraint on composite_id (ignore errors if it fails)
  BEGIN
    ALTER TABLE public.scheduled_donations
    ADD CONSTRAINT scheduled_donations_composite_id_key UNIQUE (composite_id);
    
    RAISE NOTICE 'Added unique constraint to composite_id';
  EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'Could not add unique constraint to composite_id: %', SQLERRM;
  END;
END $$;

-- Step 3: Replace the schedule_donation function with proper implementation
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
  has_blood_bank_id BOOLEAN;
  has_hospital_id BOOLEAN;
BEGIN
  -- Check for column existence
  SELECT EXISTS (
    SELECT FROM information_schema.columns 
    WHERE table_schema = 'public' 
    AND table_name = 'scheduled_donations' 
    AND column_name = 'blood_bank_id'
  ) INTO has_blood_bank_id;
  
  SELECT EXISTS (
    SELECT FROM information_schema.columns 
    WHERE table_schema = 'public' 
    AND table_name = 'scheduled_donations' 
    AND column_name = 'hospital_id'
  ) INTO has_hospital_id;
  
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
  -- Build dynamic SQL based on column existence
  IF p_facility_type = 'hospital' THEN
    -- Create base insert
    DECLARE
      sql_text TEXT;
      columns_text TEXT;
      values_text TEXT;
    BEGIN
      columns_text := 'donor_id, facility_id, facility_type, slot_id, scheduled_date, scheduled_time, status, notes';
      values_text := FORMAT('$1, $2, $3, $4, $5, $6, ''scheduled'', $7');
      
      -- Add hospital_id if column exists
      IF has_hospital_id THEN
        columns_text := columns_text || ', hospital_id';
        values_text := values_text || ', $2';
      END IF;
      
      sql_text := FORMAT('INSERT INTO scheduled_donations (%s) VALUES (%s) RETURNING id', columns_text, values_text);
      
      EXECUTE sql_text INTO v_donation_id USING 
        p_donor_id, p_facility_id, p_facility_type, p_slot_id, p_scheduled_date, p_scheduled_time, p_notes;
    END;
  ELSE -- blood_bank
    -- Create base insert
    DECLARE
      sql_text TEXT;
      columns_text TEXT;
      values_text TEXT;
    BEGIN
      columns_text := 'donor_id, facility_id, facility_type, slot_id, scheduled_date, scheduled_time, status, notes';
      values_text := FORMAT('$1, $2, $3, $4, $5, $6, ''scheduled'', $7');
      
      -- Add blood_bank_id if column exists
      IF has_blood_bank_id THEN
        columns_text := columns_text || ', blood_bank_id';
        values_text := values_text || ', $2';
      END IF;
      
      sql_text := FORMAT('INSERT INTO scheduled_donations (%s) VALUES (%s) RETURNING id', columns_text, values_text);
      
      EXECUTE sql_text INTO v_donation_id USING 
        p_donor_id, p_facility_id, p_facility_type, p_slot_id, p_scheduled_date, p_scheduled_time, p_notes;
    END;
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
GRANT EXECUTE ON FUNCTION empty_if_null(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION empty_if_null(DATE) TO authenticated; 