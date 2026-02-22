-- Create hospitals table with necessary fields
CREATE TABLE IF NOT EXISTS public.hospitals (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID REFERENCES auth.users(id) NOT NULL,
  name TEXT NOT NULL,
  address TEXT NOT NULL,
  phone VARCHAR(20) NOT NULL,
  email TEXT NOT NULL,
  website TEXT,
  operating_hours TEXT,
  registration_number TEXT NOT NULL,
  license_document_url TEXT,
  license_document_path TEXT,
  is_license_verified BOOLEAN DEFAULT false,
  latitude DOUBLE PRECISION,
  longitude DOUBLE PRECISION,
  created_at TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL,
  updated_at TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL,
  license_verified_at TIMESTAMP WITH TIME ZONE
);

-- Add constraints
ALTER TABLE hospitals
ADD CONSTRAINT hospitals_phone_check 
CHECK (phone ~ '^\+?[\d\s-]{10,}$'),
ADD CONSTRAINT hospitals_website_check 
CHECK (website ~ '^https?://.*' OR website = '');

-- Create indexes for efficient querying
CREATE INDEX IF NOT EXISTS idx_hospitals_user_id ON hospitals(user_id);
CREATE INDEX IF NOT EXISTS idx_hospitals_latitude ON hospitals(latitude);
CREATE INDEX IF NOT EXISTS idx_hospitals_longitude ON hospitals(longitude);

-- Create hospital_donation_slots table
CREATE TABLE IF NOT EXISTS public.hospital_donation_slots (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  hospital_id UUID REFERENCES hospitals(id) ON DELETE CASCADE NOT NULL,
  date DATE NOT NULL,
  start_time TIME NOT NULL,
  end_time TIME NOT NULL,
  capacity INTEGER NOT NULL,
  booked_count INTEGER DEFAULT 0,
  created_at TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL,
  updated_at TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL
);

-- Create hospital_donations table
CREATE TABLE IF NOT EXISTS public.hospital_donations (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  hospital_id UUID REFERENCES hospitals(id) NOT NULL,
  donor_id UUID REFERENCES donors(id) NOT NULL,
  slot_id UUID REFERENCES hospital_donation_slots(id),
  donation_date TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL,
  status TEXT DEFAULT 'scheduled' CHECK (status IN ('scheduled', 'completed', 'cancelled')),
  blood_group_before_test TEXT,
  blood_group_after_test TEXT,
  blood_test_document_url TEXT,
  blood_test_document_path TEXT,
  notes TEXT,
  created_at TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL,
  updated_at TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL
);

-- Create a hospital verification documents storage bucket
INSERT INTO storage.buckets (id, name, public)
VALUES ('hospital-documents', 'hospital-documents', false);

-- Set up storage bucket policies
CREATE POLICY "Hospital license uploads" ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'hospital-documents' AND
    (storage.foldername(name))[1] = 'license-documents'
  );

CREATE POLICY "Hospital license access" ON storage.objects
  FOR SELECT TO authenticated
  USING (
    bucket_id = 'hospital-documents' AND
    (storage.foldername(name))[1] = 'license-documents'
  );

-- Set up Row Level Security
ALTER TABLE hospitals ENABLE ROW LEVEL SECURITY;
ALTER TABLE hospital_donation_slots ENABLE ROW LEVEL SECURITY;
ALTER TABLE hospital_donations ENABLE ROW LEVEL SECURITY;

-- Create RLS policies
CREATE POLICY "Anyone can view hospitals" ON hospitals
  FOR SELECT TO authenticated USING (true);

CREATE POLICY "Hospitals can manage their own profile" ON hospitals
  FOR ALL TO authenticated
  USING (auth.uid() = user_id)
  WITH CHECK (auth.uid() = user_id);

CREATE POLICY "Hospitals can manage their donation slots" ON hospital_donation_slots
  FOR ALL TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM hospitals
      WHERE hospitals.id = hospital_id
      AND hospitals.user_id = auth.uid()
    )
  )
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM hospitals
      WHERE hospitals.id = hospital_id
      AND hospitals.user_id = auth.uid()
    )
  );

CREATE POLICY "Anyone can view donation slots" ON hospital_donation_slots
  FOR SELECT TO authenticated USING (true);

CREATE POLICY "Hospitals can manage donations at their facility" ON hospital_donations
  FOR ALL TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM hospitals
      WHERE hospitals.id = hospital_id
      AND hospitals.user_id = auth.uid()
    )
  )
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM hospitals
      WHERE hospitals.id = hospital_id
      AND hospitals.user_id = auth.uid()
    )
  );

CREATE POLICY "Users can view their own donations" ON hospital_donations
  FOR SELECT TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM donors
      WHERE donors.id = donor_id
      AND donors.user_id = auth.uid()
    )
  );

-- Add comments to explain table purpose
COMMENT ON TABLE hospitals IS 'Registered hospital facilities for blood donation';
COMMENT ON TABLE hospital_donation_slots IS 'Available time slots for blood donation at hospitals';
COMMENT ON TABLE hospital_donations IS 'Records of scheduled and completed blood donations at hospitals'; 