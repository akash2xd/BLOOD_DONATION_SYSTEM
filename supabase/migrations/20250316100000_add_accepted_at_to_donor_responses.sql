-- Add accepted_at column to donor_responses table
ALTER TABLE donor_responses
ADD COLUMN IF NOT EXISTS accepted_at timestamptz; 