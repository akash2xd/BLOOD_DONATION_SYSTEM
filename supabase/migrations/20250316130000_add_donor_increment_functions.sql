-- Create function to increment donor donations
CREATE OR REPLACE FUNCTION increment_donor_donations(donor_id UUID)
RETURNS INTEGER AS $$
DECLARE
  new_total INTEGER;
BEGIN
  UPDATE donors
  SET total_donations = COALESCE(total_donations, 0) + 1
  WHERE id = donor_id
  RETURNING total_donations INTO new_total;
  
  RETURN new_total;
END;
$$ LANGUAGE plpgsql;

-- Create function to increment donor points
CREATE OR REPLACE FUNCTION increment_donor_points(donor_id UUID, points INTEGER)
RETURNS INTEGER AS $$
DECLARE
  new_points INTEGER;
BEGIN
  UPDATE donors
  SET donation_points = COALESCE(donation_points, 0) + points
  WHERE id = donor_id
  RETURNING donation_points INTO new_points;
  
  RETURN new_points;
END;
$$ LANGUAGE plpgsql;

-- Grant execute permission to authenticated users
GRANT EXECUTE ON FUNCTION increment_donor_donations(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION increment_donor_points(UUID, INTEGER) TO authenticated; 