-- Direct SQL fix for scheduled_donations table structure
-- Run this in your Supabase SQL Editor to fix the composite_id and facility_id issues

-- Step 1: Add missing columns to both donation tables
DO $$
DECLARE
  has_blood_bank_id BOOLEAN;
  has_hospital_id BOOLEAN;
  has_facility_id BOOLEAN;
  has_facility_type BOOLEAN;
  has_composite_id BOOLEAN;
  has_scheduled_time_donations BOOLEAN;
  has_scheduled_time_hospital BOOLEAN;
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
  
  SELECT EXISTS (
    SELECT FROM information_schema.columns 
    WHERE table_schema = 'public' 
    AND table_name = 'scheduled_donations' 
    AND column_name = 'scheduled_time'
  ) INTO has_scheduled_time_donations;
  
  SELECT EXISTS (
    SELECT FROM information_schema.columns 
    WHERE table_schema = 'public' 
    AND table_name = 'hospital_donations' 
    AND column_name = 'scheduled_time'
  ) INTO has_scheduled_time_hospital;

  -- Add facility_id and facility_type columns if they don't exist
  IF NOT has_facility_id THEN
    ALTER TABLE public.scheduled_donations ADD COLUMN facility_id UUID;
    RAISE NOTICE 'Added facility_id column';
  END IF;
  
  IF NOT has_facility_type THEN
    ALTER TABLE public.scheduled_donations ADD COLUMN facility_type TEXT;
    RAISE NOTICE 'Added facility_type column';
  END IF;
  
  -- Add scheduled_time column to scheduled_donations if it doesn't exist
  IF NOT has_scheduled_time_donations THEN
    ALTER TABLE public.scheduled_donations ADD COLUMN scheduled_time TEXT;
    RAISE NOTICE 'Added scheduled_time column to scheduled_donations';
    
    -- Update scheduled_time from scheduled_date for existing records if possible
    BEGIN
      UPDATE public.scheduled_donations
      SET scheduled_time = to_char(scheduled_date::time, 'HH24:MI')
      WHERE scheduled_time IS NULL AND scheduled_date IS NOT NULL;
      RAISE NOTICE 'Updated scheduled_time from scheduled_date for existing records';
    EXCEPTION WHEN OTHERS THEN
      RAISE NOTICE 'Could not update scheduled_time from scheduled_date: %', SQLERRM;
    END;
  END IF;
  
  -- Add scheduled_time column to hospital_donations if it doesn't exist
  IF NOT has_scheduled_time_hospital THEN
    ALTER TABLE public.hospital_donations ADD COLUMN scheduled_time TEXT;
    RAISE NOTICE 'Added scheduled_time column to hospital_donations';
    
    -- Update scheduled_time from donation_date for existing records if possible
    BEGIN
      UPDATE public.hospital_donations
      SET scheduled_time = to_char(donation_date::time, 'HH24:MI')
      WHERE scheduled_time IS NULL AND donation_date IS NOT NULL;
      RAISE NOTICE 'Updated scheduled_time from donation_date for existing records';
    EXCEPTION WHEN OTHERS THEN
      RAISE NOTICE 'Could not update scheduled_time from donation_date: %', SQLERRM;
    END;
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
END $$;

-- Fix the status check constraint for scheduled_donations
DO $$
BEGIN
  -- Drop the existing constraint if it exists
  ALTER TABLE public.scheduled_donations 
  DROP CONSTRAINT IF EXISTS scheduled_donations_status_check;
  
  -- Add a new constraint with all valid status values including 'scheduled'
  ALTER TABLE public.scheduled_donations 
  ADD CONSTRAINT scheduled_donations_status_check
  CHECK (status IN ('pending', 'scheduled', 'in_progress', 'completed', 'cancelled', 'no_show', 'rejected', 'fulfilled'));
  
  RAISE NOTICE 'Updated status check constraint for scheduled_donations';
END $$;

-- First, check the actual type of scheduled_date
DO $$
DECLARE
  column_type TEXT;
BEGIN
  SELECT data_type 
  INTO column_type
  FROM information_schema.columns 
  WHERE table_schema = 'public' 
  AND table_name = 'scheduled_donations' 
  AND column_name = 'scheduled_date';
  
  RAISE NOTICE 'scheduled_date column type: %', column_type;
END $$;

-- Create simple functions to handle NULL values in an immutable way
CREATE OR REPLACE FUNCTION empty_if_null_uuid(uuid_val UUID)
RETURNS TEXT
LANGUAGE plpgsql IMMUTABLE
AS $$
BEGIN
  IF uuid_val IS NULL THEN
    RETURN '';
  ELSE
    RETURN uuid_val::text;
  END IF;
END;
$$;

-- Function to handle timestamp with time zone
CREATE OR REPLACE FUNCTION empty_if_null_date(date_val TIMESTAMP WITH TIME ZONE)
RETURNS TEXT
LANGUAGE plpgsql IMMUTABLE
AS $$
BEGIN
  IF date_val IS NULL THEN
    RETURN '';
  ELSE
    RETURN date_val::date::text;
  END IF;
END;
$$;

-- Function to handle scheduled_time
CREATE OR REPLACE FUNCTION empty_if_null_time(time_val TEXT)
RETURNS TEXT
LANGUAGE plpgsql IMMUTABLE
AS $$
BEGIN
  IF time_val IS NULL THEN
    RETURN '';
  ELSE
    RETURN time_val;
  END IF;
END;
$$;

-- Add a UUID generation column first for uniqueness
DO $$
BEGIN
  -- First add a temporary column for a guaranteed unique value
  ALTER TABLE public.scheduled_donations
  ADD COLUMN IF NOT EXISTS unique_id UUID DEFAULT gen_random_uuid();
  
  RAISE NOTICE 'Added unique_id column for guaranteed uniqueness';
  
  -- Update any NULL values to ensure all rows have a unique value
  UPDATE public.scheduled_donations SET unique_id = gen_random_uuid() WHERE unique_id IS NULL;
END $$;

-- Add the composite_id column with the correct definition
DO $$
BEGIN
  ALTER TABLE public.scheduled_donations
  ADD COLUMN composite_id TEXT GENERATED ALWAYS AS 
    (donor_id::text || '_' || 
     empty_if_null_uuid(facility_id) || '_' || 
     empty_if_null_date(scheduled_date) || '_' || 
     empty_if_null_time(scheduled_time) || '_' || 
     empty_if_null_uuid(unique_id)) STORED;
  
  RAISE NOTICE 'Added composite_id column with unique_id component';
  
  -- Add a unique constraint on composite_id (ignore errors if it fails)
  BEGIN
    ALTER TABLE public.scheduled_donations
    ADD CONSTRAINT scheduled_donations_composite_id_key UNIQUE (composite_id);
    
    RAISE NOTICE 'Added unique constraint to composite_id';
  EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'Could not add unique constraint to composite_id: %', SQLERRM;
  END;
END $$;

-- Helper function to normalize time input to proper format
CREATE OR REPLACE FUNCTION normalize_time_format(time_input TEXT)
RETURNS TEXT
LANGUAGE plpgsql
AS $$
DECLARE
  normalized TEXT;
BEGIN
  -- Handle common time formats
  IF time_input ~ '^[0-9]{1,2}:[0-9]{2}$' THEN
    -- Already in HH:MM format
    normalized := time_input;
  ELSIF time_input ~ '^[0-9]{1,2}:[0-9]{2}:[0-9]{2}$' THEN
    -- HH:MM:SS format, strip seconds
    normalized := substring(time_input from 1 for 5);
  ELSIF time_input ~ '^[0-9]{1,2}:[0-9]{2}\s*(AM|PM|am|pm)$' THEN
    -- 12-hour format with AM/PM, convert to 24-hour
    DECLARE
      hour_part INT;
      minute_part TEXT;
      ampm TEXT;
    BEGIN
      hour_part := CAST(split_part(time_input, ':', 1) AS INT);
      minute_part := regexp_replace(split_part(time_input, ':', 2), '\s*(AM|PM|am|pm)$', '');
      ampm := upper(regexp_replace(time_input, '^.*?(AM|PM|am|pm)$', '\1'));
      
      IF ampm = 'PM' AND hour_part < 12 THEN
        hour_part := hour_part + 12;
      ELSIF ampm = 'AM' AND hour_part = 12 THEN
        hour_part := 0;
      END IF;
      
      normalized := lpad(hour_part::text, 2, '0') || ':' || minute_part;
    END;
  ELSE
    -- Default case, try to extract time or return as is
    BEGIN
      normalized := to_char(time_input::time, 'HH24:MI');
    EXCEPTION WHEN OTHERS THEN
      normalized := time_input;
    END;
  END IF;
  
  RETURN normalized;
END;
$$;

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
  has_scheduled_time_donations BOOLEAN;
  has_scheduled_time_hospital BOOLEAN;
  existing_donation UUID;
  normalized_time TEXT;
  existing_count INTEGER;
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
  
  SELECT EXISTS (
    SELECT FROM information_schema.columns 
    WHERE table_schema = 'public' 
    AND table_name = 'scheduled_donations' 
    AND column_name = 'scheduled_time'
  ) INTO has_scheduled_time_donations;
  
  SELECT EXISTS (
    SELECT FROM information_schema.columns 
    WHERE table_schema = 'public' 
    AND table_name = 'hospital_donations' 
    AND column_name = 'scheduled_time'
  ) INTO has_scheduled_time_hospital;
  
  -- Ensure scheduled_time columns exist
  IF NOT has_scheduled_time_donations THEN
    ALTER TABLE public.scheduled_donations ADD COLUMN scheduled_time TEXT;
    RAISE NOTICE 'Added scheduled_time column to scheduled_donations in function';
  END IF;
  
  IF NOT has_scheduled_time_hospital THEN
    ALTER TABLE public.hospital_donations ADD COLUMN scheduled_time TEXT;
    RAISE NOTICE 'Added scheduled_time column to hospital_donations in function';
  END IF;
  
  -- Normalize the time format
  normalized_time := normalize_time_format(p_scheduled_time);
  RAISE NOTICE 'Normalized time: % from input: %', normalized_time, p_scheduled_time;
  
  -- Instead of failing hard, check for existing active donation and handle gracefully
  SELECT COUNT(*) INTO existing_count
  FROM scheduled_donations
  WHERE donor_id = p_donor_id
    AND facility_id = p_facility_id
    AND scheduled_date::date = p_scheduled_date::date
    AND scheduled_time = normalized_time
    AND status IN ('pending', 'scheduled', 'in_progress');
    
  IF existing_count > 0 THEN
    -- Check if there are any cancelled donations that we can reuse
    SELECT id INTO existing_donation
    FROM scheduled_donations
    WHERE donor_id = p_donor_id
      AND facility_id = p_facility_id
      AND scheduled_date::date = p_scheduled_date::date
      AND scheduled_time = normalized_time
      AND status = 'cancelled';
      
    IF existing_donation IS NOT NULL THEN
      -- Reuse the cancelled donation by updating its status
      UPDATE scheduled_donations
      SET status = 'scheduled', notes = p_notes
      WHERE id = existing_donation;
      
      RETURN existing_donation;
    ELSE
      -- If no cancelled ones to reuse, raise the error
      RAISE EXCEPTION 'Donor already has an active donation scheduled for this date/time at this facility';
    END IF;
  END IF;
  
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
      columns_text := 'donor_id, facility_id, facility_type, slot_id, scheduled_date, scheduled_time, status, notes, unique_id';
      values_text := FORMAT('$1, $2, $3, $4, $5, $6, ''scheduled'', $7, gen_random_uuid()');
      
      -- Add hospital_id if column exists
      IF has_hospital_id THEN
        columns_text := columns_text || ', hospital_id';
        values_text := values_text || ', $2';
      END IF;
      
      sql_text := FORMAT('INSERT INTO scheduled_donations (%s) VALUES (%s) RETURNING id', columns_text, values_text);
      
      EXECUTE sql_text INTO v_donation_id USING 
        p_donor_id, p_facility_id, p_facility_type, p_slot_id, p_scheduled_date, normalized_time, p_notes;
    END;
  ELSE -- blood_bank
    -- Create base insert
    DECLARE
      sql_text TEXT;
      columns_text TEXT;
      values_text TEXT;
    BEGIN
      columns_text := 'donor_id, facility_id, facility_type, slot_id, scheduled_date, scheduled_time, status, notes, unique_id';
      values_text := FORMAT('$1, $2, $3, $4, $5, $6, ''scheduled'', $7, gen_random_uuid()');
      
      -- Add blood_bank_id if column exists
      IF has_blood_bank_id THEN
        columns_text := columns_text || ', blood_bank_id';
        values_text := values_text || ', $2';
      END IF;
      
      sql_text := FORMAT('INSERT INTO scheduled_donations (%s) VALUES (%s) RETURNING id', columns_text, values_text);
      
      EXECUTE sql_text INTO v_donation_id USING 
        p_donor_id, p_facility_id, p_facility_type, p_slot_id, p_scheduled_date, normalized_time, p_notes;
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
GRANT EXECUTE ON FUNCTION empty_if_null_uuid(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION empty_if_null_date(TIMESTAMP WITH TIME ZONE) TO authenticated;
GRANT EXECUTE ON FUNCTION empty_if_null_time(TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION normalize_time_format(TEXT) TO authenticated; 