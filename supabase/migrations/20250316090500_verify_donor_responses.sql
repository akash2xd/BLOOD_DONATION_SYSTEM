-- Drop and recreate the donor_responses table to ensure correct structure
DROP TABLE IF EXISTS donor_responses CASCADE;

CREATE TABLE donor_responses (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  request_id uuid REFERENCES emergency_requests(id) NOT NULL,
  donor_id uuid REFERENCES donors(id) NOT NULL,
  response text NOT NULL,
  response_time timestamptz DEFAULT now(),
  created_at timestamptz DEFAULT now(),
  updated_at timestamptz DEFAULT now(),
  CONSTRAINT unique_donor_request UNIQUE(donor_id, request_id)
);

-- Enable RLS
ALTER TABLE donor_responses ENABLE ROW LEVEL SECURITY;

-- Create basic policy
CREATE POLICY "Enable all access for authenticated users"
  ON donor_responses
  FOR ALL
  TO authenticated
  USING (true)
  WITH CHECK (true);

-- Create indexes
CREATE INDEX IF NOT EXISTS idx_donor_responses_request ON donor_responses(request_id);
CREATE INDEX IF NOT EXISTS idx_donor_responses_donor ON donor_responses(donor_id);