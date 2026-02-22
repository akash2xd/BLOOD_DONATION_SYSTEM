-- Fix booking slots errors and implement proper capacity management
-- This migration fixes the slot booking process and adds proper capacity tracking

-- First, make sure we have the generate_series function for time types
CREATE OR REPLACE FUNCTION generate_time_series(
  start_time TIME,
  end_time TIME,
  step_interval INTERVAL
)
RETURNS SETOF TIME AS $$
BEGIN
  RETURN QUERY
  WITH RECURSIVE time_series AS (
    SELECT start_time AS t
    UNION ALL
    SELECT (t + step_interval)::TIME 
    FROM time_series 
    WHERE (t + step_interval) <= end_time
  )
  SELECT t FROM time_series;
END;
$$ LANGUAGE plpgsql;

-- Drop the problematic function if it exists
DROP FUNCTION IF EXISTS get_available_slots(UUID, DATE);

-- Create a better function to get available slots by date and facility ID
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

-- Ensure the hospital_donations table tracks the original slot capacity
ALTER TABLE hospital_donations
ADD COLUMN IF NOT EXISTS original_slot_capacity INTEGER;

-- Create a function to update donation status and handle slot capacity
CREATE OR REPLACE FUNCTION update_donation_status()
RETURNS TRIGGER AS $$
BEGIN
  -- When status changes to a final state (confirmed/rejected/cancelled)
  IF OLD.status != NEW.status THEN
    -- For hospital donations
    IF TG_TABLE_NAME = 'hospital_donations' THEN
      -- If cancellation, nothing to do as we calculate available spots dynamically
      
      -- If confirmation, update donor status and last donation date
      IF NEW.status = 'completed' THEN
        -- Get donor gender to determine next eligibility date (90 days for males, 120 for females)
        UPDATE donors d
        SET 
          last_donation_date = NEW.donation_date,
          is_available = FALSE,
          status = 'cooldown',
          next_available_date = 
            CASE 
              WHEN (SELECT gender FROM user_profiles p WHERE p.user_id = d.user_id) = 'female' 
              THEN NEW.donation_date + INTERVAL '120 days'
              ELSE NEW.donation_date + INTERVAL '90 days'
            END,
          donation_count = d.donation_count + 1,
          reward_points = d.reward_points + 100
        FROM user_profiles p
        WHERE d.id = NEW.donor_id AND p.user_id = d.user_id;
      END IF;
    END IF;
    
    -- For blood bank/scheduled donations
    IF TG_TABLE_NAME = 'scheduled_donations' THEN      
      -- If confirmation, update donor status and last donation date
      IF NEW.status = 'completed' THEN
        -- Get donor gender to determine next eligibility date
        UPDATE donors d
        SET 
          last_donation_date = NEW.scheduled_date,
          is_available = FALSE,
          status = 'cooldown',
          next_available_date = 
            CASE 
              WHEN (SELECT gender FROM user_profiles p WHERE p.user_id = d.user_id) = 'female' 
              THEN NEW.scheduled_date + INTERVAL '120 days'
              ELSE NEW.scheduled_date + INTERVAL '90 days'
            END,
          donation_count = d.donation_count + 1,
          reward_points = d.reward_points + 100
        FROM user_profiles p
        WHERE d.id = NEW.donor_id AND p.user_id = d.user_id;
      END IF;
    END IF;
  END IF;
  
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- Add triggers to update status
DROP TRIGGER IF EXISTS update_hospital_donation_status ON hospital_donations;
CREATE TRIGGER update_hospital_donation_status
AFTER UPDATE OF status ON hospital_donations
FOR EACH ROW
EXECUTE FUNCTION update_donation_status();

DROP TRIGGER IF EXISTS update_scheduled_donation_status ON scheduled_donations;
CREATE TRIGGER update_scheduled_donation_status
AFTER UPDATE OF status ON scheduled_donations
FOR EACH ROW
EXECUTE FUNCTION update_donation_status();

-- Make sure the scheduled_donations table has all the fields we need
ALTER TABLE scheduled_donations
ADD COLUMN IF NOT EXISTS status TEXT DEFAULT 'pending',
ADD COLUMN IF NOT EXISTS notes TEXT;

-- Make sure the hospital_donations table has all the fields we need
ALTER TABLE hospital_donations
ADD COLUMN IF NOT EXISTS status TEXT DEFAULT 'scheduled',
ADD COLUMN IF NOT EXISTS notes TEXT;

-- Add these tables to realtime publication
DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM pg_publication 
    WHERE pubname = 'supabase_realtime'
  ) THEN
    -- Add tables to existing publication
    ALTER PUBLICATION supabase_realtime 
    ADD TABLE IF NOT EXISTS scheduled_donations, hospital_donations;
  ELSE
    -- Create publication if it doesn't exist
    CREATE PUBLICATION supabase_realtime FOR 
    TABLE scheduled_donations, hospital_donations;
  END IF;
END $$;

-- Add RLS policies for scheduled_donations table
ALTER TABLE scheduled_donations ENABLE ROW LEVEL SECURITY;

-- Drop existing policies
DROP POLICY IF EXISTS "Donors can see their own scheduled donations" ON scheduled_donations;
DROP POLICY IF EXISTS "Blood banks can see scheduled donations at their facility" ON scheduled_donations;
DROP POLICY IF EXISTS "Donors can insert their own scheduled donations" ON scheduled_donations;
DROP POLICY IF EXISTS "Donors can update their own scheduled donations" ON scheduled_donations;
DROP POLICY IF EXISTS "Blood banks can update scheduled donations at their facility" ON scheduled_donations;

-- Create policies
CREATE POLICY "Donors can see their own scheduled donations"
ON scheduled_donations
FOR SELECT
TO authenticated
USING (
  donor_id IN (SELECT id FROM donors WHERE user_id = auth.uid())
);

CREATE POLICY "Blood banks can see scheduled donations at their facility"
ON scheduled_donations
FOR SELECT
TO authenticated
USING (
  blood_bank_id IN (SELECT id FROM blood_banks WHERE user_id = auth.uid())
);

CREATE POLICY "Donors can insert their own scheduled donations"
ON scheduled_donations
FOR INSERT
TO authenticated
WITH CHECK (
  donor_id IN (SELECT id FROM donors WHERE user_id = auth.uid())
);

CREATE POLICY "Donors can update their own scheduled donations" 
ON scheduled_donations
FOR UPDATE
TO authenticated
USING (
  donor_id IN (SELECT id FROM donors WHERE user_id = auth.uid())
  AND status NOT IN ('completed', 'rejected')
);

CREATE POLICY "Blood banks can update scheduled donations at their facility"
ON scheduled_donations
FOR UPDATE
TO authenticated
USING (
  blood_bank_id IN (SELECT id FROM blood_banks WHERE user_id = auth.uid())
);

-- Add RLS policies for hospital_donations table
ALTER TABLE hospital_donations ENABLE ROW LEVEL SECURITY;

-- Drop existing policies
DROP POLICY IF EXISTS "Donors can see their own hospital donations" ON hospital_donations;
DROP POLICY IF EXISTS "Hospitals can see donations at their facility" ON hospital_donations;
DROP POLICY IF EXISTS "Donors can insert their own hospital donations" ON hospital_donations;
DROP POLICY IF EXISTS "Donors can update their own hospital donations" ON hospital_donations;
DROP POLICY IF EXISTS "Hospitals can update donations at their facility" ON hospital_donations;

-- Create policies
CREATE POLICY "Donors can see their own hospital donations"
ON hospital_donations
FOR SELECT
TO authenticated
USING (
  donor_id IN (SELECT id FROM donors WHERE user_id = auth.uid())
);

CREATE POLICY "Hospitals can see donations at their facility"
ON hospital_donations
FOR SELECT
TO authenticated
USING (
  hospital_id IN (SELECT id FROM hospitals WHERE user_id = auth.uid())
);

CREATE POLICY "Donors can insert their own hospital donations"
ON hospital_donations
FOR INSERT
TO authenticated
WITH CHECK (
  donor_id IN (SELECT id FROM donors WHERE user_id = auth.uid())
);

CREATE POLICY "Donors can update their own hospital donations" 
ON hospital_donations
FOR UPDATE
TO authenticated
USING (
  donor_id IN (SELECT id FROM donors WHERE user_id = auth.uid())
  AND status NOT IN ('completed', 'rejected')
);

CREATE POLICY "Hospitals can update donations at their facility"
ON hospital_donations
FOR UPDATE
TO authenticated
USING (
  hospital_id IN (SELECT id FROM hospitals WHERE user_id = auth.uid())
);

-- Add indices for performance
CREATE INDEX IF NOT EXISTS idx_scheduled_donations_donor_id ON scheduled_donations(donor_id);
CREATE INDEX IF NOT EXISTS idx_scheduled_donations_blood_bank_id ON scheduled_donations(blood_bank_id);
CREATE INDEX IF NOT EXISTS idx_scheduled_donations_status ON scheduled_donations(status);
CREATE INDEX IF NOT EXISTS idx_scheduled_donations_scheduled_date ON scheduled_donations(scheduled_date);

CREATE INDEX IF NOT EXISTS idx_hospital_donations_donor_id ON hospital_donations(donor_id);
CREATE INDEX IF NOT EXISTS idx_hospital_donations_hospital_id ON hospital_donations(hospital_id);
CREATE INDEX IF NOT EXISTS idx_hospital_donations_status ON hospital_donations(status);
CREATE INDEX IF NOT EXISTS idx_hospital_donations_donation_date ON hospital_donations(donation_date); 