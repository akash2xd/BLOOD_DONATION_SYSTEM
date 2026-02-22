-- Description: This migration fixes issues with donation history tracking and verification
-- It ensures that when a hospital verifies a blood donation:
-- 1. The donation_history table is updated
-- 2. The donor's next eligible date is updated
-- 3. The donor's availability status is changed
-- 4. The donor's last donation date is updated
-- 5. The number of blood units donated is tracked

--------------------------------------------------
-- STEP 1: CREATE/ALTER TABLES AND ADD COLUMNS
--------------------------------------------------

-- First, ensure hospital_donations has all necessary columns
ALTER TABLE public.hospital_donations ADD COLUMN IF NOT EXISTS units_donated INTEGER DEFAULT 1;
ALTER TABLE public.hospital_donations ADD COLUMN IF NOT EXISTS blood_group_after_test TEXT;
ALTER TABLE public.hospital_donations ADD COLUMN IF NOT EXISTS verified_by UUID REFERENCES auth.users(id);
ALTER TABLE public.hospital_donations ADD COLUMN IF NOT EXISTS verified_at TIMESTAMP WITH TIME ZONE;
ALTER TABLE public.hospital_donations ADD COLUMN IF NOT EXISTS notes TEXT;

-- Ensure scheduled_donations has verification columns too
ALTER TABLE public.scheduled_donations ADD COLUMN IF NOT EXISTS verified_by UUID REFERENCES auth.users(id);
ALTER TABLE public.scheduled_donations ADD COLUMN IF NOT EXISTS verified_at TIMESTAMP WITH TIME ZONE;
ALTER TABLE public.scheduled_donations ADD COLUMN IF NOT EXISTS units_donated INTEGER DEFAULT 1;
ALTER TABLE public.scheduled_donations ADD COLUMN IF NOT EXISTS blood_group_after_test TEXT;
ALTER TABLE public.scheduled_donations ADD COLUMN IF NOT EXISTS notes TEXT;

-- Ensure donor_rewards table has all necessary columns
ALTER TABLE public.donor_rewards ADD COLUMN IF NOT EXISTS lifetime_donations INTEGER DEFAULT 0;
ALTER TABLE public.donor_rewards ADD COLUMN IF NOT EXISTS points INTEGER DEFAULT 0;
ALTER TABLE public.donor_rewards ADD COLUMN IF NOT EXISTS current_tier TEXT DEFAULT 'bronze';
ALTER TABLE public.donor_rewards ADD COLUMN IF NOT EXISTS achievements JSONB DEFAULT '[]'::jsonb;
ALTER TABLE public.donor_rewards ADD COLUMN IF NOT EXISTS updated_at TIMESTAMP WITH TIME ZONE DEFAULT NOW();

-- Create or modify donation_history table with all necessary columns first
DO $$
BEGIN
  -- Create the table if it doesn't exist
  IF NOT EXISTS (
    SELECT 1 FROM information_schema.tables
    WHERE table_schema = 'public' AND table_name = 'donation_history'
  ) THEN
    CREATE TABLE public.donation_history (
      id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
      donor_id UUID REFERENCES public.donors(id) ON DELETE CASCADE,
      donation_date TIMESTAMP WITH TIME ZONE DEFAULT NOW(),
      blood_type TEXT,
      donation_type TEXT DEFAULT 'hospital', -- 'hospital', 'blood_bank', 'emergency'
      facility_id UUID,
      facility_name TEXT,
      hospital_id UUID,
      blood_bank_id UUID,
      units_donated INTEGER DEFAULT 1,
      points_earned INTEGER DEFAULT 100,
      recipient_name TEXT,
      verified_by UUID REFERENCES auth.users(id),
      verified_at TIMESTAMP WITH TIME ZONE,
      created_at TIMESTAMP WITH TIME ZONE DEFAULT NOW(),
      updated_at TIMESTAMP WITH TIME ZONE DEFAULT NOW()
    );
  ELSE
    -- The table exists, add any missing columns
    IF NOT EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'donation_history' AND column_name = 'facility_id'
    ) THEN
      ALTER TABLE public.donation_history ADD COLUMN facility_id UUID;
    END IF;
    
    IF NOT EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'donation_history' AND column_name = 'hospital_id'
    ) THEN
      ALTER TABLE public.donation_history ADD COLUMN hospital_id UUID;
    END IF;
    
    IF NOT EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'donation_history' AND column_name = 'blood_bank_id'
    ) THEN
      ALTER TABLE public.donation_history ADD COLUMN blood_bank_id UUID;
    END IF;
    
    IF NOT EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'donation_history' AND column_name = 'units_donated'
    ) THEN
      ALTER TABLE public.donation_history ADD COLUMN units_donated INTEGER DEFAULT 1;
    END IF;
  END IF;
END
$$;

-- Add foreign key constraints if tables exist
DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM information_schema.tables
    WHERE table_schema = 'public' AND table_name = 'hospitals'
  ) THEN
    ALTER TABLE public.donation_history 
    DROP CONSTRAINT IF EXISTS donation_history_hospital_id_fkey;
    
    ALTER TABLE public.donation_history 
    ADD CONSTRAINT donation_history_hospital_id_fkey
    FOREIGN KEY (hospital_id) REFERENCES public.hospitals(id) ON DELETE SET NULL;
  END IF;
  
  IF EXISTS (
    SELECT 1 FROM information_schema.tables
    WHERE table_schema = 'public' AND table_name = 'blood_banks'
  ) THEN
    ALTER TABLE public.donation_history 
    DROP CONSTRAINT IF EXISTS donation_history_blood_bank_id_fkey;
    
    ALTER TABLE public.donation_history 
    ADD CONSTRAINT donation_history_blood_bank_id_fkey
    FOREIGN KEY (blood_bank_id) REFERENCES public.blood_banks(id) ON DELETE SET NULL;
  END IF;
END
$$;

-- Add index to speed up queries
CREATE INDEX IF NOT EXISTS donation_history_donor_id_idx ON public.donation_history(donor_id);

--------------------------------------------------
-- STEP 2: CREATE OR REPLACE FUNCTIONS
--------------------------------------------------

-- Update donation status function
CREATE OR REPLACE FUNCTION update_donation_status()
RETURNS TRIGGER AS $$
BEGIN
  -- When status changes to a final state (confirmed/rejected/cancelled)
  IF OLD.status != NEW.status THEN
    -- For hospital donations
    IF TG_TABLE_NAME = 'hospital_donations' THEN
      -- If confirmation, update donor status and last donation date
      IF NEW.status = 'completed' THEN
        -- Get donor gender to determine next eligibility date (90 days for males, 120 for females)
        UPDATE donors d
        SET 
          last_donation_date = NEW.donation_date,
          is_available = FALSE,
          status = 'cooldown',
          next_eligible_date = 
            CASE 
              WHEN (SELECT gender FROM user_profiles p WHERE p.user_id = d.user_id) = 'female' 
              THEN NEW.donation_date + INTERVAL '120 days'
              ELSE NEW.donation_date + INTERVAL '90 days'
            END,
          donation_points = COALESCE(d.donation_points, 0) + (COALESCE(NEW.units_donated, 1) * 100),
          total_donations = COALESCE(d.total_donations, 0) + COALESCE(NEW.units_donated, 1)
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
          next_eligible_date = 
            CASE 
              WHEN (SELECT gender FROM user_profiles p WHERE p.user_id = d.user_id) = 'female' 
              THEN NEW.scheduled_date + INTERVAL '120 days'
              ELSE NEW.scheduled_date + INTERVAL '90 days'
            END,
          donation_points = COALESCE(d.donation_points, 0) + 100,
          total_donations = COALESCE(d.total_donations, 0) + 1
        FROM user_profiles p
        WHERE d.id = NEW.donor_id AND p.user_id = d.user_id;
      END IF;
    END IF;
  END IF;
  
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- Create a dedicated function to handle donation verification that updates all tables
CREATE OR REPLACE FUNCTION update_donor_after_donation_verification()
RETURNS TRIGGER AS $$
BEGIN
    -- Only update donor if donation is verified as completed
    IF NEW.status = 'completed' AND OLD.status != 'completed' THEN
        -- Step 1: Update the donor record
        UPDATE public.donors AS d
        SET 
            last_donation_date = NEW.donation_date,
            is_available = FALSE,
            status = 'cooldown',
            next_eligible_date = NEW.donation_date + INTERVAL '90 days',
            donation_points = COALESCE(d.donation_points, 0) + (COALESCE(NEW.units_donated, 1) * 100),
            total_donations = COALESCE(d.total_donations, 0) + COALESCE(NEW.units_donated, 1),
            updated_at = NOW()
        WHERE d.id = NEW.donor_id;
        
        -- Step 2: Add to donation history
        INSERT INTO public.donation_history (
            donor_id,
            donation_date,
            blood_type,
            donation_type,
            facility_id,
            facility_name,
            hospital_id,
            units_donated,
            points_earned,
            verified_by,
            verified_at
        ) VALUES (
            NEW.donor_id,
            NEW.donation_date,
            COALESCE(NEW.blood_group_after_test, NEW.donor_blood_group),
            'hospital',
            NEW.hospital_id,
            NEW.hospital_name,
            NEW.hospital_id,
            COALESCE(NEW.units_donated, 1),
            COALESCE(NEW.units_donated, 1) * 100,
            NEW.verified_by,
            NEW.verified_at
        )
        ON CONFLICT DO NOTHING;
        
        -- Step 3: Update donor rewards
        WITH donor_totals AS (
            SELECT COUNT(*) AS donation_count
            FROM donation_history
            WHERE donor_id = NEW.donor_id
        )
        INSERT INTO public.donor_rewards (
            donor_id, 
            points, 
            lifetime_donations,
            current_tier,
            updated_at
        )
        SELECT
            NEW.donor_id, 
            (COALESCE(NEW.units_donated, 1) * 100), 
            COALESCE(donation_count, 1),
            CASE
                WHEN COALESCE(donation_count, 0) >= 20 THEN 'platinum'
                WHEN COALESCE(donation_count, 0) >= 10 THEN 'gold'
                WHEN COALESCE(donation_count, 0) >= 5 THEN 'silver'
                ELSE 'bronze'
            END,
            NOW()
        FROM donor_totals
        ON CONFLICT (donor_id) 
        DO UPDATE SET
            points = donor_rewards.points + (COALESCE(NEW.units_donated, 1) * 100),
            lifetime_donations = EXCLUDED.lifetime_donations,
            current_tier = EXCLUDED.current_tier,
            updated_at = NOW();
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- Drop the existing functions to recreate with the right signature
DO $$
DECLARE
  func_exists boolean;
BEGIN
  -- Check and drop all possible versions of verify_hospital_donation with different parameter lists
  DROP FUNCTION IF EXISTS verify_hospital_donation(UUID, TEXT, UUID);
  DROP FUNCTION IF EXISTS verify_hospital_donation(UUID, TEXT, UUID, TEXT);
  DROP FUNCTION IF EXISTS verify_hospital_donation(UUID, TEXT, UUID, TEXT, TEXT);
  DROP FUNCTION IF EXISTS verify_hospital_donation(UUID, TEXT, UUID, TEXT, TEXT, INTEGER);
  
  -- Try to find any other versions we might have missed
  FOR func_exists IN 
    SELECT EXISTS (
      SELECT 1 FROM pg_proc 
      WHERE proname = 'verify_hospital_donation'
    )
  LOOP
    IF func_exists THEN
      -- Drop any remaining functions with this name
      EXECUTE 'DROP FUNCTION IF EXISTS verify_hospital_donation CASCADE';
      EXIT;
    END IF;
  END LOOP;
END
$$;

DROP FUNCTION IF EXISTS get_hospital_scheduled_donations(UUID);

-- Create main verification function for hospital donations with units donated
CREATE OR REPLACE FUNCTION verify_hospital_donation(
  p_donation_id UUID,
  p_status TEXT,
  p_verified_by UUID,
  p_blood_group_after_test TEXT DEFAULT NULL,
  p_notes TEXT DEFAULT NULL,
  p_units_donated INTEGER DEFAULT 1
)
RETURNS BOOLEAN AS $$
DECLARE
  v_donor_id UUID;
  v_donation_date TIMESTAMP WITH TIME ZONE;
  v_blood_type TEXT;
  v_hospital_id UUID;
  v_hospital_name TEXT;
  v_donor_name TEXT;
BEGIN
  -- Step 1: Update the donation record with units donated
  UPDATE public.hospital_donations
  SET 
    status = p_status,
    verified_by = p_verified_by,
    verified_at = NOW(),
    blood_group_after_test = COALESCE(p_blood_group_after_test, blood_group_after_test),
    notes = CASE WHEN p_notes IS NOT NULL THEN 
                COALESCE(notes, '') || E'\n' || p_notes
            ELSE 
                notes 
            END,
    units_donated = COALESCE(p_units_donated, units_donated, 1),
    updated_at = NOW()
  WHERE id = p_donation_id
  RETURNING 
    donor_id, 
    donation_date, 
    COALESCE(blood_group_after_test, donor_blood_group) AS blood_type,
    hospital_id,
    hospital_name
  INTO 
    v_donor_id, 
    v_donation_date, 
    v_blood_type,
    v_hospital_id,
    v_hospital_name;

  -- Get donor name for history
  SELECT first_name || ' ' || last_name INTO v_donor_name
  FROM donors
  WHERE id = v_donor_id;
  
  -- Step 2: If donation is completed, update donation history
  IF p_status = 'completed' AND v_donor_id IS NOT NULL THEN
    -- Insert into donation history
    INSERT INTO public.donation_history (
      donor_id,
      donation_date,
      blood_type,
      donation_type,
      facility_id,
      facility_name,
      hospital_id,  -- Add specific hospital_id
      units_donated,
      points_earned,
      verified_by,
      verified_at
    ) VALUES (
      v_donor_id,
      v_donation_date,
      v_blood_type,
      'hospital',
      v_hospital_id,
      v_hospital_name,
      v_hospital_id,  -- Set hospital_id explicitly
      p_units_donated,
      p_units_donated * 100,
      p_verified_by,
      NOW()
    );
    
    -- Step 3: Update donor with the correct column names
    UPDATE public.donors AS d
    SET 
      last_donation_date = v_donation_date,
      is_available = FALSE,
      status = 'cooldown',
      next_eligible_date = v_donation_date + INTERVAL '90 days',
      donation_points = COALESCE(d.donation_points, 0) + (p_units_donated * 100),
      total_donations = COALESCE(d.total_donations, 0) + p_units_donated,
      updated_at = NOW()
    WHERE d.id = v_donor_id;
    
    -- Step 4: Update donor rewards
    BEGIN
      WITH donor_totals AS (
        SELECT 
          SUM(units_donated) AS total_units,
          COUNT(*) AS donation_count
        FROM donation_history
        WHERE donor_id = v_donor_id
      )
      INSERT INTO public.donor_rewards (
        donor_id, 
        points, 
        lifetime_donations,
        current_tier,
        updated_at
      )
      SELECT
        v_donor_id, 
        (p_units_donated * 100), 
        COALESCE(donation_count, 1),
        CASE
          WHEN COALESCE(donation_count, 0) >= 20 THEN 'platinum'
          WHEN COALESCE(donation_count, 0) >= 10 THEN 'gold'
          WHEN COALESCE(donation_count, 0) >= 5 THEN 'silver'
          ELSE 'bronze'
        END,
        NOW()
      FROM donor_totals
      ON CONFLICT (donor_id) 
      DO UPDATE SET
        points = donor_rewards.points + (p_units_donated * 100),
        lifetime_donations = EXCLUDED.lifetime_donations,
        current_tier = EXCLUDED.current_tier,
        updated_at = NOW();
    EXCEPTION WHEN OTHERS THEN
      -- Continue even if donor rewards update fails
      NULL;
    END;
  END IF;
  
  RETURN FOUND;
END;
$$ LANGUAGE plpgsql;

-- Create function to get hospital scheduled donations
CREATE OR REPLACE FUNCTION get_hospital_scheduled_donations(hospital_id_param UUID)
RETURNS TABLE (
  id UUID,
  donor_id UUID,
  donor_name TEXT,
  donor_blood_group TEXT, 
  donation_date TIMESTAMP WITH TIME ZONE,
  slot_time TEXT,
  status TEXT,
  verified_by UUID,
  verified_at TIMESTAMP WITH TIME ZONE,
  units_donated INTEGER,
  blood_group_after_test TEXT,
  notes TEXT
) AS $$
BEGIN
  RETURN QUERY
  SELECT 
    hd.id,
    hd.donor_id,
    d.first_name || ' ' || d.last_name AS donor_name,
    hd.donor_blood_group,
    hd.donation_date,
    hd.slot_time,
    hd.status,
    hd.verified_by,
    hd.verified_at,
    COALESCE(hd.units_donated, 1) AS units_donated,
    hd.blood_group_after_test,
    hd.notes
  FROM 
    hospital_donations hd
  JOIN
    donors d ON hd.donor_id = d.id
  WHERE 
    hd.hospital_id = hospital_id_param
  ORDER BY
    hd.donation_date DESC, hd.slot_time ASC;
END;
$$ LANGUAGE plpgsql;

--------------------------------------------------
-- STEP 3: CREATE TRIGGERS
--------------------------------------------------

-- Drop existing trigger on hospital_donations if needed and recreate
DROP TRIGGER IF EXISTS update_donor_after_donation_verification ON public.hospital_donations;

-- Create a trigger for hospital_donations to update donor info after verification
CREATE TRIGGER update_donor_after_donation_verification
AFTER UPDATE OF status ON public.hospital_donations
FOR EACH ROW
WHEN (NEW.status = 'completed' AND (OLD.status IS NULL OR OLD.status <> 'completed'))
EXECUTE FUNCTION update_donor_after_donation_verification();

--------------------------------------------------
-- STEP 4: ADD RLS POLICIES
--------------------------------------------------

-- Enable RLS on donation_history
ALTER TABLE public.donation_history ENABLE ROW LEVEL SECURITY;

-- Drop existing policies
DROP POLICY IF EXISTS "Allow donors to view their own donation history" ON public.donation_history;
DROP POLICY IF EXISTS "Allow admins to view all donation history" ON public.donation_history;
DROP POLICY IF EXISTS "Allow staff to view donation history" ON public.donation_history;
DROP POLICY IF EXISTS "Hospitals can view their own donation history" ON public.donation_history;

-- Create policies with the columns we know exist
CREATE POLICY "Allow donors to view their own donation history"
ON public.donation_history
FOR SELECT
USING (
  auth.uid() IN (
    SELECT user_id FROM public.donors WHERE id = donor_id
  )
);

CREATE POLICY "Allow admins to view all donation history"
ON public.donation_history
FOR ALL
USING (
  auth.uid() IN (
    SELECT id FROM auth.users WHERE auth.users.raw_app_meta_data->>'role' = 'admin'
  )
);

CREATE POLICY "Allow staff to view donation history"
ON public.donation_history
FOR SELECT
USING (
  auth.uid() IN (
    SELECT id FROM auth.users WHERE auth.users.raw_app_meta_data->>'role' = 'staff'
  )
);

-- Create safer hospital policy
CREATE POLICY "Hospitals can view their own donation history"
ON public.donation_history
FOR SELECT
USING (
  auth.uid() IN (
    SELECT user_id FROM public.hospitals WHERE hospital_id = id
  ) OR 
  auth.uid() IN (
    SELECT id FROM auth.users WHERE auth.users.raw_app_meta_data->>'role' = 'staff'
  )
);

--------------------------------------------------
-- STEP 5: GRANT PERMISSIONS & REALTIME
--------------------------------------------------

-- Fix the hospital_donations status constraint to allow 'pending'
DO $$
BEGIN
  -- Drop and recreate the constraint to include 'pending'
  ALTER TABLE public.hospital_donations 
  DROP CONSTRAINT IF EXISTS hospital_donations_status_check;
  
  ALTER TABLE public.hospital_donations 
  ADD CONSTRAINT hospital_donations_status_check
  CHECK (status IN ('pending', 'scheduled', 'confirmed', 'completed', 'cancelled', 'no_show', 'rejected'));
END $$;

-- Grant execute permissions to all users for these functions
GRANT EXECUTE ON FUNCTION verify_hospital_donation TO authenticated;
GRANT EXECUTE ON FUNCTION get_hospital_scheduled_donations TO authenticated;
GRANT EXECUTE ON FUNCTION update_donor_after_donation_verification TO authenticated;

-- Ensure real-time publications include these tables
DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime'
  ) THEN
    -- Check if hospital_donations is already in the publication
    IF NOT EXISTS (
      SELECT 1 FROM pg_publication_tables 
      WHERE pubname = 'supabase_realtime' 
      AND tablename = 'hospital_donations'
    ) THEN
      ALTER PUBLICATION supabase_realtime ADD TABLE hospital_donations;
    END IF;
    
    -- Check if donation_history is already in the publication
    IF NOT EXISTS (
      SELECT 1 FROM pg_publication_tables 
      WHERE pubname = 'supabase_realtime' 
      AND tablename = 'donation_history'
    ) THEN
      ALTER PUBLICATION supabase_realtime ADD TABLE donation_history;
    END IF;
    
    -- Check if scheduled_donations is already in the publication
    IF NOT EXISTS (
      SELECT 1 FROM pg_publication_tables 
      WHERE pubname = 'supabase_realtime' 
      AND tablename = 'scheduled_donations'
    ) THEN
      ALTER PUBLICATION supabase_realtime ADD TABLE scheduled_donations;
    END IF;
    
    -- Check if donor_rewards is already in the publication
    IF NOT EXISTS (
      SELECT 1 FROM pg_publication_tables 
      WHERE pubname = 'supabase_realtime' 
      AND tablename = 'donor_rewards'
    ) THEN
      ALTER PUBLICATION supabase_realtime ADD TABLE donor_rewards;
    END IF;
  END IF;
END$$;
