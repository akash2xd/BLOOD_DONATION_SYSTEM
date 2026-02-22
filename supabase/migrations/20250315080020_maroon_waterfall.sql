/*
  # Add Blood Bank Notifications Table

  1. New Tables
    - `blood_bank_notifications`
      - Track notifications for blood banks
      - Store request details and status

  2. Security
    - Enable RLS
    - Add policies for blood bank access
*/

CREATE TABLE IF NOT EXISTS blood_bank_notifications (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  blood_bank_id uuid REFERENCES blood_banks(id) NOT NULL,
  request_id uuid REFERENCES blood_bank_requests(id) NOT NULL,
  status text NOT NULL DEFAULT 'pending',
  created_at timestamptz DEFAULT now(),
  updated_at timestamptz DEFAULT now()
);

-- Enable RLS
ALTER TABLE blood_bank_notifications ENABLE ROW LEVEL SECURITY;

-- Policies for blood_bank_notifications
CREATE POLICY "Blood banks can view their notifications"
  ON blood_bank_notifications
  FOR SELECT
  TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM blood_banks
      WHERE blood_banks.id = blood_bank_notifications.blood_bank_id
      AND blood_banks.user_id = auth.uid()
    )
  );

-- Add trigger for updated_at
CREATE TRIGGER update_blood_bank_notifications_updated_at
  BEFORE UPDATE ON blood_bank_notifications
  FOR EACH ROW
  EXECUTE FUNCTION update_updated_at_column();

-- Add blood_bank_id to blood_bank_requests table
ALTER TABLE blood_bank_requests
ADD COLUMN blood_bank_id uuid REFERENCES blood_banks(id);