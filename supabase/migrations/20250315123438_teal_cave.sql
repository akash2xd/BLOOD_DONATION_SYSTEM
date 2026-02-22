/*
  # Add Blood Bank Request Confirmation System

  1. Changes
    - Add confirmation fields to blood_bank_requests table
    - Add confirmation fields to blood_bank_notifications table
    - Add trigger to update request status when both parties confirm

  2. Security
    - Maintain existing RLS policies
    - Ensure data integrity during confirmation process
*/

-- Add confirmation fields to blood_bank_requests
ALTER TABLE blood_bank_requests
ADD COLUMN IF NOT EXISTS recipient_confirmed boolean DEFAULT false,
ADD COLUMN IF NOT EXISTS recipient_confirmation_date timestamptz,
ADD COLUMN IF NOT EXISTS recipient_notes text;

-- Add confirmation fields to blood_bank_notifications
ALTER TABLE blood_bank_notifications
ADD COLUMN IF NOT EXISTS blood_bank_confirmed boolean DEFAULT false,
ADD COLUMN IF NOT EXISTS blood_bank_confirmation_date timestamptz,
ADD COLUMN IF NOT EXISTS blood_bank_notes text,
ADD COLUMN IF NOT EXISTS units_provided integer;

-- Create function to check and update request status
CREATE OR REPLACE FUNCTION check_request_confirmation()
RETURNS TRIGGER AS $$
BEGIN
  -- Check if both parties have confirmed
  IF EXISTS (
    SELECT 1
    FROM blood_bank_requests r
    JOIN blood_bank_notifications n ON n.request_id = r.id
    WHERE r.id = NEW.request_id
    AND r.recipient_confirmed = true
    AND n.blood_bank_confirmed = true
  ) THEN
    -- Update request status to completed
    UPDATE blood_bank_requests
    SET status = 'completed'
    WHERE id = NEW.request_id;

    -- Update blood inventory
    UPDATE blood_inventory
    SET 
      units_available = units_available - NEW.units_provided,
      last_updated = now()
    WHERE blood_bank_id = NEW.blood_bank_id
    AND blood_type = (
      SELECT blood_type 
      FROM blood_bank_requests 
      WHERE id = NEW.request_id
    );
  END IF;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- Create triggers for confirmation checks
CREATE TRIGGER check_blood_bank_confirmation
  AFTER UPDATE OF blood_bank_confirmed
  ON blood_bank_notifications
  FOR EACH ROW
  WHEN (NEW.blood_bank_confirmed = true)
  EXECUTE FUNCTION check_request_confirmation();

CREATE TRIGGER check_recipient_confirmation
  AFTER UPDATE OF recipient_confirmed
  ON blood_bank_requests
  FOR EACH ROW
  WHEN (NEW.recipient_confirmed = true)
  EXECUTE FUNCTION check_request_confirmation();