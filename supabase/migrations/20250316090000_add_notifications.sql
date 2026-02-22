-- Drop existing policies if they exist
DO $$ 
BEGIN
    DROP POLICY IF EXISTS "Users can view their own notifications" ON notifications;
    DROP POLICY IF EXISTS "Users can update their own notifications" ON notifications;
EXCEPTION
    WHEN undefined_table THEN 
        NULL;
END $$;

-- Create notifications table if it doesn't exist
CREATE TABLE IF NOT EXISTS notifications (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid REFERENCES auth.users NOT NULL,
  title text NOT NULL,
  message text NOT NULL,
  type text NOT NULL,
  read boolean DEFAULT false,
  data jsonb DEFAULT '{}',
  created_at timestamptz DEFAULT now(),
  updated_at timestamptz DEFAULT now()
);

-- Enable RLS
ALTER TABLE notifications ENABLE ROW LEVEL SECURITY;

-- Policies for notifications
CREATE POLICY "Users can view their own notifications"
  ON notifications
  FOR SELECT
  TO authenticated
  USING (auth.uid() = user_id);

CREATE POLICY "Users can update their own notifications"
  ON notifications
  FOR UPDATE
  TO authenticated
  USING (auth.uid() = user_id);

-- Add trigger for updated_at
DROP TRIGGER IF EXISTS update_notifications_updated_at ON notifications;
CREATE TRIGGER update_notifications_updated_at
  BEFORE UPDATE ON notifications
  FOR EACH ROW
  EXECUTE FUNCTION update_updated_at_column();

-- Add index for user_id
DROP INDEX IF EXISTS idx_notifications_user;
CREATE INDEX idx_notifications_user ON notifications(user_id);

-- Function to create notification for blood request
CREATE OR REPLACE FUNCTION create_blood_request_notification()
RETURNS TRIGGER AS $$
DECLARE
  request_user_id uuid;
  donor_data jsonb;
  emergency_request record;
BEGIN
  -- Get the emergency request details
  SELECT * INTO emergency_request
  FROM emergency_requests
  WHERE id = NEW.request_id;

  -- Get donor information
  SELECT jsonb_build_object(
    'donor_id', d.id,
    'name', d.first_name || ' ' || d.last_name,
    'phone', d.phone,
    'blood_type', d.blood_type,
    'request_id', NEW.request_id,
    'patient_name', emergency_request.patient_name,
    'hospital_name', emergency_request.hospital_name
  ) INTO donor_data
  FROM donors d
  WHERE d.id = NEW.donor_id;

  -- Create notification
  INSERT INTO notifications (
    user_id,
    title,
    message,
    type,
    data
  ) VALUES (
    emergency_request.user_id,
    'New Blood Donation Offer',
    format('A donor has offered to donate blood for %s at %s', emergency_request.patient_name, emergency_request.hospital_name),
    'blood_offer',
    donor_data
  );

  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- Create trigger for donor responses
DROP TRIGGER IF EXISTS create_blood_request_notification_trigger ON donor_responses;
CREATE TRIGGER create_blood_request_notification_trigger
  AFTER INSERT ON donor_responses
  FOR EACH ROW
  EXECUTE FUNCTION create_blood_request_notification();