-- Fix the get_available_slots function to match the expected parameter order
DROP FUNCTION IF EXISTS get_available_slots(UUID, DATE);
DROP FUNCTION IF EXISTS get_available_slots(DATE, UUID, TEXT);

-- Create the function with the correct parameter order
CREATE OR REPLACE FUNCTION get_available_slots(
  p_date DATE,
  p_facility_id UUID,
  p_facility_type TEXT
) 
RETURNS TABLE (
  id UUID,
  facility_id UUID,
  facility_name TEXT,
  address TEXT,
  day_of_week TEXT,
  date DATE,
  start_time TEXT,
  end_time TEXT,
  capacity INTEGER,
  available INTEGER,
  slot_interval INTEGER
) 
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
BEGIN
  -- Return the appropriate slots based on facility type
  IF p_facility_type = 'blood_bank' THEN
    RETURN QUERY
    SELECT 
      s.id,
      bb.id AS facility_id,
      bb.name AS facility_name,
      bb.address,
      s.day_of_week,
      p_date AS date,
      s.start_time::TEXT,
      s.end_time::TEXT,
      s.capacity,
      s.capacity - COALESCE(s.booked_count, 0) AS available,
      60 AS slot_interval -- default interval in minutes
    FROM 
      blood_bank_slots s
    JOIN 
      blood_banks bb ON s.blood_bank_id = bb.id
    WHERE 
      s.blood_bank_id = p_facility_id
      AND (
        (s.date IS NULL AND EXTRACT(DOW FROM p_date) = CASE 
                                                    WHEN s.day_of_week = 'Sunday' THEN 0
                                                    WHEN s.day_of_week = 'Monday' THEN 1
                                                    WHEN s.day_of_week = 'Tuesday' THEN 2
                                                    WHEN s.day_of_week = 'Wednesday' THEN 3
                                                    WHEN s.day_of_week = 'Thursday' THEN 4
                                                    WHEN s.day_of_week = 'Friday' THEN 5
                                                    WHEN s.day_of_week = 'Saturday' THEN 6
                                                    ELSE NULL
                                                  END)
        OR s.date = p_date
      )
      AND (s.capacity - COALESCE(s.booked_count, 0)) > 0;
  
  ELSIF p_facility_type = 'hospital' THEN
    RETURN QUERY
    SELECT 
      s.id,
      h.id AS facility_id,
      h.name AS facility_name,
      h.address,
      s.day_of_week,
      p_date AS date,
      s.start_time::TEXT,
      s.end_time::TEXT,
      s.capacity,
      s.capacity - COALESCE(s.booked_count, 0) AS available,
      60 AS slot_interval -- default interval in minutes
    FROM 
      hospital_donation_slots s
    JOIN 
      hospitals h ON s.hospital_id = h.id
    WHERE 
      s.hospital_id = p_facility_id
      AND (
        (s.date IS NULL AND EXTRACT(DOW FROM p_date) = CASE 
                                                    WHEN s.day_of_week = 'Sunday' THEN 0
                                                    WHEN s.day_of_week = 'Monday' THEN 1
                                                    WHEN s.day_of_week = 'Tuesday' THEN 2
                                                    WHEN s.day_of_week = 'Wednesday' THEN 3
                                                    WHEN s.day_of_week = 'Thursday' THEN 4
                                                    WHEN s.day_of_week = 'Friday' THEN 5
                                                    WHEN s.day_of_week = 'Saturday' THEN 6
                                                    ELSE NULL
                                                  END)
        OR s.date = p_date
      )
      AND (s.capacity - COALESCE(s.booked_count, 0)) > 0;
  ELSE
    -- Return empty result if invalid facility type
    RETURN;
  END IF;
END;
$$;

GRANT EXECUTE ON FUNCTION get_available_slots(DATE, UUID, TEXT) TO authenticated;

-- Add composite_id to scheduled_donations if it doesn't exist
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT FROM information_schema.columns 
    WHERE table_schema = 'public' 
    AND table_name = 'scheduled_donations' 
    AND column_name = 'composite_id'
  ) THEN
    ALTER TABLE public.scheduled_donations
    ADD COLUMN composite_id TEXT GENERATED ALWAYS AS 
      (donor_id::text || '_' || facility_id::text || '_' || scheduled_date::text) STORED;

    -- Add a unique constraint on composite_id
    ALTER TABLE public.scheduled_donations
    ADD CONSTRAINT scheduled_donations_composite_id_key UNIQUE (composite_id);
  END IF;
END
$$;

-- Create a more robust get_slots_for_date function for fallback
CREATE OR REPLACE FUNCTION get_slots_for_date(
  p_date DATE,
  p_facility_id UUID,
  p_facility_type TEXT
)
RETURNS TABLE (
  id UUID,
  facility_id UUID,
  date DATE,
  day_of_week TEXT,
  start_time TEXT,
  end_time TEXT,
  capacity INTEGER,
  available INTEGER,
  booked_count INTEGER
)
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
BEGIN
  IF p_facility_type = 'hospital' THEN
    RETURN QUERY
    SELECT 
      s.id,
      s.hospital_id AS facility_id,
      p_date AS date,
      s.day_of_week,
      s.start_time::TEXT,
      s.end_time::TEXT, 
      s.capacity,
      s.capacity - COALESCE(s.booked_count, 0) AS available,
      COALESCE(s.booked_count, 0) AS booked_count
    FROM 
      hospital_donation_slots s
    WHERE 
      s.hospital_id = p_facility_id
      AND (
        (s.date IS NULL AND EXTRACT(DOW FROM p_date) = CASE 
                                                    WHEN s.day_of_week = 'Sunday' THEN 0
                                                    WHEN s.day_of_week = 'Monday' THEN 1
                                                    WHEN s.day_of_week = 'Tuesday' THEN 2
                                                    WHEN s.day_of_week = 'Wednesday' THEN 3
                                                    WHEN s.day_of_week = 'Thursday' THEN 4
                                                    WHEN s.day_of_week = 'Friday' THEN 5
                                                    WHEN s.day_of_week = 'Saturday' THEN 6
                                                    ELSE NULL
                                                  END)
        OR s.date = p_date
      );
  ELSIF p_facility_type = 'blood_bank' THEN
    RETURN QUERY
    SELECT 
      s.id,
      s.blood_bank_id AS facility_id,
      p_date AS date,
      s.day_of_week,
      s.start_time::TEXT,
      s.end_time::TEXT, 
      s.capacity,
      s.capacity - COALESCE(s.booked_count, 0) AS available,
      COALESCE(s.booked_count, 0) AS booked_count
    FROM 
      blood_bank_slots s
    WHERE 
      s.blood_bank_id = p_facility_id
      AND (
        (s.date IS NULL AND EXTRACT(DOW FROM p_date) = CASE 
                                                    WHEN s.day_of_week = 'Sunday' THEN 0
                                                    WHEN s.day_of_week = 'Monday' THEN 1
                                                    WHEN s.day_of_week = 'Tuesday' THEN 2
                                                    WHEN s.day_of_week = 'Wednesday' THEN 3
                                                    WHEN s.day_of_week = 'Thursday' THEN 4
                                                    WHEN s.day_of_week = 'Friday' THEN 5
                                                    WHEN s.day_of_week = 'Saturday' THEN 6
                                                    ELSE NULL
                                                  END)
        OR s.date = p_date
      );
  ELSE
    -- Invalid facility type, return empty set
    RETURN;
  END IF;
END;
$$;

GRANT EXECUTE ON FUNCTION get_slots_for_date(DATE, UUID, TEXT) TO authenticated;

-- Create a helper function to schedule donations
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

  -- Insert the scheduled donation
  INSERT INTO scheduled_donations (
    donor_id,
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
    p_facility_type,
    p_slot_id,
    p_scheduled_date,
    p_scheduled_time,
    'scheduled',
    p_notes
  )
  RETURNING id INTO v_donation_id;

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