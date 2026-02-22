-- Add city and state columns to blood_banks table
ALTER TABLE public.blood_banks
ADD COLUMN IF NOT EXISTS city TEXT,
ADD COLUMN IF NOT EXISTS state TEXT;

-- Set default values for existing records
UPDATE public.blood_banks
SET city = 'Unknown', state = 'Unknown'
WHERE city IS NULL OR state IS NULL;

-- Update blood_banks table to include user_id for authentication
ALTER TABLE public.blood_banks
ADD COLUMN IF NOT EXISTS user_id UUID REFERENCES auth.users(id);

-- Create an index for better performance
CREATE INDEX IF NOT EXISTS idx_blood_banks_city_state ON public.blood_banks(city, state);

-- Refresh the schema cache so the new columns are immediately available
NOTIFY pgrst, 'reload schema'; 