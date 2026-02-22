-- Fix the foreign key reference for accepted_donor_id
ALTER TABLE public.emergency_requests DROP CONSTRAINT IF EXISTS emergency_requests_accepted_donor_id_fkey;
ALTER TABLE public.emergency_requests ALTER COLUMN accepted_donor_id TYPE UUID;
ALTER TABLE public.emergency_requests ADD CONSTRAINT emergency_requests_accepted_donor_id_fkey 
FOREIGN KEY (accepted_donor_id) REFERENCES public.donors(id); 