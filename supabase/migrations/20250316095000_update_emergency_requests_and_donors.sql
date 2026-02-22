-- Update emergency_requests table
ALTER TABLE emergency_requests
ADD COLUMN IF NOT EXISTS fulfilled_by UUID REFERENCES donors(id),
ADD COLUMN IF NOT EXISTS fulfilled_at TIMESTAMPTZ;

-- Update the status enum
ALTER TABLE emergency_requests
DROP CONSTRAINT IF EXISTS emergency_requests_status_check;

ALTER TABLE emergency_requests
ADD CONSTRAINT emergency_requests_status_check
CHECK (status IN ('pending', 'in_progress', 'fulfilled', 'cancelled'));

-- Add new columns to donors table
ALTER TABLE donors
ADD COLUMN IF NOT EXISTS last_donation_date TIMESTAMPTZ,
ADD COLUMN IF NOT EXISTS next_eligible_date TIMESTAMPTZ,
ADD COLUMN IF NOT EXISTS total_donations INTEGER DEFAULT 0,
ADD COLUMN IF NOT EXISTS donation_points INTEGER DEFAULT 0;

-- Create donation history table if it doesn't exist
CREATE TABLE IF NOT EXISTS donation_history (
  id UUID DEFAULT uuid_generate_v4() PRIMARY KEY,
  donor_id UUID REFERENCES donors(id) NOT NULL,
  request_id UUID REFERENCES emergency_requests(id) NOT NULL,
  donation_date TIMESTAMPTZ NOT NULL,
  blood_type TEXT NOT NULL,
  recipient_name TEXT NOT NULL,
  points_earned INTEGER NOT NULL,
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW()
);

-- Add handled column to notifications if it doesn't exist
ALTER TABLE notifications
ADD COLUMN IF NOT EXISTS handled BOOLEAN DEFAULT FALSE; 