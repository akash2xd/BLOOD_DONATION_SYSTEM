-- Create a function to increment numeric columns
CREATE OR REPLACE FUNCTION increment(row_id uuid, amount int)
RETURNS void AS $$
BEGIN
  UPDATE donors
  SET 
    total_donations = COALESCE(total_donations, 0) + CASE WHEN amount = 1 THEN amount ELSE 0 END,
    donation_points = COALESCE(donation_points, 0) + CASE WHEN amount = 100 THEN amount ELSE 0 END
  WHERE id = row_id;
END;
$$ LANGUAGE plpgsql;

-- Grant execute permission to authenticated users
GRANT EXECUTE ON FUNCTION increment TO authenticated; 