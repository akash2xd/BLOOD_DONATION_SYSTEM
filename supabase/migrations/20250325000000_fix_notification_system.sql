-- Add function to get user ID from donor ID
CREATE OR REPLACE FUNCTION public.get_user_id_from_donor_id(donor_id_param UUID)
RETURNS UUID
LANGUAGE sql
SECURITY DEFINER
AS $$
  SELECT user_id FROM public.donors WHERE id = donor_id_param;
$$;

-- Fix existing notification policies to be more permissive
DROP POLICY IF EXISTS "Users can create notifications" ON public.notifications;
DROP POLICY IF EXISTS "Users can insert notifications for others" ON public.notifications;
DROP POLICY IF EXISTS "System can create notifications" ON public.notifications;

-- Create a more permissive insert policy
CREATE POLICY "Anyone can create notifications"
  ON public.notifications
  FOR INSERT
  TO authenticated
  WITH CHECK (true);

-- Grant explicit permissions
GRANT ALL ON TABLE public.notifications TO authenticated;
GRANT ALL ON TABLE public.notifications TO service_role; 