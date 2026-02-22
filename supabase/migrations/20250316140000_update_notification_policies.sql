-- Drop existing notification policies
DROP POLICY IF EXISTS "Users can view their own notifications" ON notifications;
DROP POLICY IF EXISTS "Users can update their own notifications" ON notifications;
DROP POLICY IF EXISTS "Users can view notifications" ON notifications;
DROP POLICY IF EXISTS "Users can update notifications" ON notifications;

-- Add new policies for notifications
CREATE POLICY "Users can view notifications"
  ON notifications
  FOR SELECT
  TO authenticated
  USING (
    -- Allow users to view notifications if they:
    -- 1. Are the donor mentioned in the notification
    -- 2. Are the owner of the emergency request mentioned in the notification
    -- 3. Are the user the notification is directed to
    EXISTS (
      SELECT 1 FROM donors
      WHERE donors.id = (notifications.data->>'donor_id')::UUID
      AND donors.user_id = auth.uid()
    ) OR
    EXISTS (
      SELECT 1 FROM emergency_requests
      WHERE emergency_requests.id = (notifications.data->>'request_id')::UUID
      AND emergency_requests.user_id = auth.uid()
    ) OR
    notifications.user_id = auth.uid()
  );

CREATE POLICY "Users can update notifications"
  ON notifications
  FOR UPDATE
  TO authenticated
  USING (
    -- Same conditions as view policy
    EXISTS (
      SELECT 1 FROM donors
      WHERE donors.id = (notifications.data->>'donor_id')::UUID
      AND donors.user_id = auth.uid()
    ) OR
    EXISTS (
      SELECT 1 FROM emergency_requests
      WHERE emergency_requests.id = (notifications.data->>'request_id')::UUID
      AND emergency_requests.user_id = auth.uid()
    ) OR
    notifications.user_id = auth.uid()
  )
  WITH CHECK (
    -- Same conditions as USING clause
    EXISTS (
      SELECT 1 FROM donors
      WHERE donors.id = (notifications.data->>'donor_id')::UUID
      AND donors.user_id = auth.uid()
    ) OR
    EXISTS (
      SELECT 1 FROM emergency_requests
      WHERE emergency_requests.id = (notifications.data->>'request_id')::UUID
      AND emergency_requests.user_id = auth.uid()
    ) OR
    notifications.user_id = auth.uid()
  );

-- Drop existing indexes if they exist
DROP INDEX IF EXISTS idx_notifications_user_id;
DROP INDEX IF EXISTS idx_notifications_created_at;

-- Add index to improve notification query performance
CREATE INDEX IF NOT EXISTS idx_notifications_user_id ON notifications(user_id);
CREATE INDEX IF NOT EXISTS idx_notifications_created_at ON notifications(created_at DESC);

-- Drop existing cleanup function and trigger
DROP TRIGGER IF EXISTS cleanup_old_notifications_trigger ON notifications;
DROP FUNCTION IF EXISTS cleanup_old_notifications();

-- Add trigger to clean up old notifications
CREATE OR REPLACE FUNCTION cleanup_old_notifications()
RETURNS trigger AS $$
BEGIN
  DELETE FROM notifications
  WHERE created_at < NOW() - INTERVAL '30 days'
  AND read = true
  AND handled = true;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER cleanup_old_notifications_trigger
  AFTER INSERT ON notifications
  FOR EACH STATEMENT
  EXECUTE FUNCTION cleanup_old_notifications(); 