-- Fix Blood Bank Notifications System

-- Add missing policies
CREATE POLICY "Users can create blood bank notifications"
  ON blood_bank_notifications
  FOR INSERT
  TO authenticated
  WITH CHECK (true);

CREATE POLICY "Users can update blood bank notifications"
  ON blood_bank_notifications
  FOR UPDATE
  TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM blood_banks
      WHERE blood_banks.id = blood_bank_notifications.blood_bank_id
      AND blood_banks.user_id = auth.uid()
    )
  );

-- Add indexes for better performance
CREATE INDEX IF NOT EXISTS idx_blood_bank_notifications_blood_bank_id 
  ON blood_bank_notifications(blood_bank_id);
CREATE INDEX IF NOT EXISTS idx_blood_bank_notifications_request_id 
  ON blood_bank_notifications(request_id);