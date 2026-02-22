-- IMMEDIATE FIX FOR FUNCTION AMBIGUITY
-- Execute this in the Supabase SQL Editor to fix the function ambiguity issue

-- Drop any existing get_available_slots functions to avoid ambiguity
DO $$
BEGIN
  -- Drop all possible variants of get_available_slots
  DROP FUNCTION IF EXISTS get_available_slots(UUID, DATE);
  DROP FUNCTION IF EXISTS get_available_slots(UUID, DATE, TEXT);
  DROP FUNCTION IF EXISTS get_blood_bank_available_slots(UUID, DATE);
  DROP FUNCTION IF EXISTS get_hospital_available_slots(UUID, DATE);
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'Error dropping functions: %', SQLERRM;
END $$;

-- Create a better get_available_slots function that works for both facility types
CREATE OR REPLACE FUNCTION get_available_slots(
  p_facility_id UUID,
  p_date DATE,
  p_facility_type TEXT DEFAULT 'blood_bank'
)
RETURNS TABLE (
  slot_id UUID,
  start_time TIME,
  end_time TIME,
  available_spots INTEGER,
  total_capacity INTEGER
)
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  v_day_of_week INTEGER;
  v_day_of_week_text TEXT;
BEGIN
  -- Get day of week in multiple formats for better matching
  v_day_of_week := EXTRACT(DOW FROM p_date);
  v_day_of_week_text := INITCAP(TRIM(TO_CHAR(p_date, 'Day')));
  
  RAISE NOTICE 'Fetching slots for facility_id=%, date=%, day=%/%', 
    p_facility_id, p_date, v_day_of_week, v_day_of_week_text;
  
  IF p_facility_type = 'blood_bank' THEN
    -- Blood bank slots
    RETURN QUERY
    SELECT 
      bbs.id as slot_id,
      bbs.start_time,
      bbs.end_time,
      -- Calculate available spots (capacity minus existing bookings)
      GREATEST(0, COALESCE(bbs.capacity, bbs.max_donors_per_slot) - (
        SELECT COUNT(*)::INTEGER
        FROM scheduled_donations sd
        WHERE sd.blood_bank_id = p_facility_id
          AND DATE(sd.scheduled_date) = p_date
          AND sd.status NOT IN ('cancelled', 'rejected')
          AND (sd.scheduled_date::TIME BETWEEN bbs.start_time AND bbs.end_time)
      )) as available_spots,
      COALESCE(bbs.capacity, bbs.max_donors_per_slot) as total_capacity
    FROM 
      blood_bank_slots bbs
    WHERE 
      bbs.blood_bank_id = p_facility_id
      AND (
        bbs.day_of_week = v_day_of_week OR 
        POSITION(LOWER(v_day_of_week_text) IN LOWER(COALESCE(bbs.day_of_week_text, ''))) > 0
      )
    ORDER BY
      bbs.start_time;
  ELSE
    -- Hospital slots
    RETURN QUERY
    SELECT 
      hds.id as slot_id,
      hds.start_time,
      hds.end_time,
      -- Calculate available spots (capacity minus existing bookings)
      GREATEST(0, hds.capacity - (
        SELECT COUNT(*)::INTEGER
        FROM hospital_donations hd
        WHERE hd.hospital_id = p_facility_id
          AND DATE(hd.donation_date) = p_date
          AND hd.status NOT IN ('cancelled', 'rejected')
          AND (hd.donation_date::TIME BETWEEN hds.start_time AND hds.end_time)
      )) as available_spots,
      hds.capacity as total_capacity
    FROM 
      hospital_donation_slots hds
    WHERE 
      hds.hospital_id = p_facility_id
      AND (
        POSITION(LOWER(v_day_of_week_text) IN LOWER(hds.day_of_week)) > 0 OR
        POSITION(LOWER(hds.day_of_week) IN LOWER(v_day_of_week_text)) > 0
      )
    ORDER BY
      hds.start_time;
  END IF;
END;
$$;

-- Explicitly grant EXECUTE permission on the function for the anon and authenticated roles
GRANT EXECUTE ON FUNCTION get_available_slots(UUID, DATE, TEXT) TO anon, authenticated;

-- Expose the function via RPC for direct frontend access
COMMENT ON FUNCTION get_available_slots IS 'Get available donation slots for blood banks or hospitals with capacity information';

-- Also create or replace book_donation_slot to use the cleaned-up get_available_slots
CREATE OR REPLACE FUNCTION book_donation_slot(
  p_donor_id UUID,
  p_facility_id UUID,
  p_slot_id UUID,
  p_scheduled_date TIMESTAMP WITH TIME ZONE,
  p_facility_type TEXT DEFAULT 'blood_bank',
  p_notes TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  v_donation_id UUID;
  v_available_spots INTEGER;
  v_total_capacity INTEGER;
BEGIN
  -- Check if slots are available
  IF p_facility_type = 'blood_bank' THEN
    SELECT available_spots, total_capacity INTO v_available_spots, v_total_capacity
    FROM get_available_slots(p_facility_id, p_scheduled_date::DATE, p_facility_type)
    WHERE slot_id = p_slot_id;
    
    IF v_available_spots <= 0 THEN
      RAISE EXCEPTION 'No available spots for this slot';
    END IF;
    
    -- Create scheduled donation record
    INSERT INTO scheduled_donations (
      donor_id,
      blood_bank_id,
      slot_id,
      scheduled_date,
      status,
      notes
    ) VALUES (
      p_donor_id,
      p_facility_id,
      p_slot_id,
      p_scheduled_date,
      'pending',
      p_notes
    ) RETURNING id INTO v_donation_id;
  ELSE
    SELECT available_spots, total_capacity INTO v_available_spots, v_total_capacity
    FROM get_available_slots(p_facility_id, p_scheduled_date::DATE, p_facility_type)
    WHERE slot_id = p_slot_id;
    
    IF v_available_spots <= 0 THEN
      RAISE EXCEPTION 'No available spots for this slot';
    END IF;
    
    -- Create hospital donation record
    INSERT INTO hospital_donations (
      donor_id,
      hospital_id,
      slot_id,
      donation_date,
      status,
      notes,
      original_slot_capacity
    ) VALUES (
      p_donor_id,
      p_facility_id,
      p_slot_id,
      p_scheduled_date,
      'pending',
      p_notes,
      v_total_capacity
    ) RETURNING id INTO v_donation_id;
  END IF;
  
  RETURN v_donation_id;
END;
$$;

-- Explicitly grant EXECUTE permission on the booking function
GRANT EXECUTE ON FUNCTION book_donation_slot(UUID, UUID, UUID, TIMESTAMP WITH TIME ZONE, TEXT, TEXT) TO authenticated;

-- Expose the booking function via RPC
COMMENT ON FUNCTION book_donation_slot IS 'Book a donation slot with capacity management'; 