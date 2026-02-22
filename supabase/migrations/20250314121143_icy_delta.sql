/*
  # Add Scheduler Function for Donor Reset

  1. New Function
    - Create a function to handle scheduling donor availability reset
    - Function will be called by Edge Function to reset donor status

  2. Security
    - Function is accessible only to authenticated users
*/

-- Create function to reset donor availability
CREATE OR REPLACE FUNCTION reset_donor_availability(donor_id uuid)
RETURNS void AS $$
BEGIN
  UPDATE donors
  SET 
    is_available = true,
    status = 'active'
  WHERE id = donor_id;
END;
$$ LANGUAGE plpgsql;

-- Grant execute permission to authenticated users
GRANT EXECUTE ON FUNCTION reset_donor_availability TO authenticated;