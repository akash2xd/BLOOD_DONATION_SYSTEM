-- Fix day_of_week column in blood_bank_slots to support string-based querying
-- This migration addresses the error "invalid input syntax for type integer: 'Monday'"

-- First, add day_of_week_text column if it doesn't exist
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

-- Create modified version of the get_blood_bank_available_slots function
-- that can handle either numeric or text day of week
CREATE OR REPLACE FUNCTION get_blood_bank_available_slots(
    p_blood_bank_id UUID,
    p_date DATE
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
    -- Get both numeric and text versions of the day of week
    v_day_of_week := EXTRACT(DOW FROM p_date);
    SELECT TO_CHAR(p_date, 'Day') INTO v_day_of_week_text;
    v_day_of_week_text := TRIM(v_day_of_week_text);
    
    RETURN QUERY
    SELECT 
        bbs.id as slot_id,
        bbs.start_time,
        bbs.end_time,
        -- Calculate available spots
        GREATEST(0, COALESCE(bbs.capacity, bbs.max_donors_per_slot) - (
            SELECT COUNT(*)
            FROM scheduled_donations sd
            WHERE sd.blood_bank_id = p_blood_bank_id
            AND DATE(sd.scheduled_date) = p_date
            AND sd.status != 'cancelled'
            AND (sd.scheduled_date::time BETWEEN bbs.start_time AND bbs.end_time)
        )) as available_spots,
        COALESCE(bbs.capacity, bbs.max_donors_per_slot) as total_capacity
    FROM 
        blood_bank_slots bbs
    WHERE 
        bbs.blood_bank_id = p_blood_bank_id
        AND (bbs.day_of_week = v_day_of_week OR bbs.day_of_week_text = v_day_of_week_text)
    ORDER BY
        bbs.start_time;
END;
$$;

-- Create a new function specifically for the fetchDirectSlots method
CREATE OR REPLACE FUNCTION get_slots_by_day_name(
    p_day_of_week TEXT
)
RETURNS TABLE (
    id UUID,
    blood_bank_id UUID,
    hospital_id UUID,
    day_of_week TEXT,
    start_time TIME,
    end_time TIME,
    capacity INTEGER,
    slot_type TEXT
)
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
    day_num INTEGER;
BEGIN
    -- First, standardize the day name by trimming and ensuring proper format
    p_day_of_week := TRIM(p_day_of_week);
    
    -- Convert day of week to corresponding integer (0 = Sunday, 1 = Monday, etc.)
    day_num := CASE
        WHEN p_day_of_week = 'Sunday' THEN 0
        WHEN p_day_of_week = 'Monday' THEN 1
        WHEN p_day_of_week = 'Tuesday' THEN 2
        WHEN p_day_of_week = 'Wednesday' THEN 3
        WHEN p_day_of_week = 'Thursday' THEN 4
        WHEN p_day_of_week = 'Friday' THEN 5
        WHEN p_day_of_week = 'Saturday' THEN 6
        ELSE NULL
    END;

    -- Get blood bank slots, using both text and integer matching
    RETURN QUERY
    SELECT 
        bbs.id,
        bbs.blood_bank_id,
        NULL::UUID as hospital_id,
        COALESCE(bbs.day_of_week_text, 
            CASE 
                WHEN bbs.day_of_week = 0 THEN 'Sunday'
                WHEN bbs.day_of_week = 1 THEN 'Monday'
                WHEN bbs.day_of_week = 2 THEN 'Tuesday'
                WHEN bbs.day_of_week = 3 THEN 'Wednesday'
                WHEN bbs.day_of_week = 4 THEN 'Thursday'
                WHEN bbs.day_of_week = 5 THEN 'Friday'
                WHEN bbs.day_of_week = 6 THEN 'Saturday'
                ELSE 'Unknown'
            END) as day_of_week,
        bbs.start_time,
        bbs.end_time,
        COALESCE(bbs.capacity, bbs.max_donors_per_slot) as capacity,
        'blood_bank' as slot_type
    FROM blood_bank_slots bbs
    WHERE bbs.day_of_week = day_num OR bbs.day_of_week_text = p_day_of_week
    
    UNION ALL
    
    -- Get hospital slots
    SELECT 
        hds.id,
        NULL::UUID as blood_bank_id,
        hds.hospital_id,
        hds.day_of_week,
        hds.start_time,
        hds.end_time,
        hds.capacity,
        'hospital' as slot_type
    FROM hospital_donation_slots hds
    WHERE hds.day_of_week = p_day_of_week;
END;
$$;

-- Modify the DonationFacilityList component's direct query to work with the database
DO $$
BEGIN
    -- Create an index to speed up querying by day_of_week_text
    IF NOT EXISTS (
        SELECT 1 FROM pg_indexes 
        WHERE tablename = 'blood_bank_slots' 
        AND indexname = 'idx_blood_bank_slots_day_of_week_text'
    ) THEN
        CREATE INDEX idx_blood_bank_slots_day_of_week_text 
        ON blood_bank_slots(day_of_week_text);
    END IF;
    
    -- Add tables to real-time publication if needed
    IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') THEN
        -- Check if tables are already in the publication before adding them
        IF NOT EXISTS (
            SELECT 1 FROM pg_publication_tables 
            WHERE pubname = 'supabase_realtime' 
            AND tablename = 'hospital_donation_slots'
        ) THEN
            ALTER PUBLICATION supabase_realtime ADD TABLE hospital_donation_slots;
        END IF;
        
        IF NOT EXISTS (
            SELECT 1 FROM pg_publication_tables 
            WHERE pubname = 'supabase_realtime' 
            AND tablename = 'blood_bank_slots'
        ) THEN
            ALTER PUBLICATION supabase_realtime ADD TABLE blood_bank_slots;
        END IF;
    END IF;
END;
$$;

-- Refresh the schema cache to make sure the changes are available
NOTIFY pgrst, 'reload schema'; 