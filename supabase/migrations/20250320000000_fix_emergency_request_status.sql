-- Drop the status check constraint
ALTER TABLE public.emergency_requests DROP CONSTRAINT IF EXISTS emergency_requests_status_check;

-- Add the status check constraint back with the correct values
ALTER TABLE public.emergency_requests ADD CONSTRAINT emergency_requests_status_check 
CHECK (status IN ('pending', 'in_progress', 'fulfilled', 'cancelled')); 