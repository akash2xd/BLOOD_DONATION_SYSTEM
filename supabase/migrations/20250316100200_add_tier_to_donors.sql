-- Add tier column to donors table
ALTER TABLE donors
ADD COLUMN IF NOT EXISTS tier text DEFAULT 'bronze';

-- Create function to update donor tier based on points
CREATE OR REPLACE FUNCTION update_donor_tier()
RETURNS TRIGGER AS $$
BEGIN
  -- Update donor tier based on points
  UPDATE donors
  SET tier = CASE
    WHEN NEW.donation_points >= 1000 THEN 'platinum'
    WHEN NEW.donation_points >= 500 THEN 'gold'
    WHEN NEW.donation_points >= 200 THEN 'silver'
    ELSE 'bronze'
  END
  WHERE id = NEW.id;
  
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- Create trigger for donor tier updates
DROP TRIGGER IF EXISTS donor_tier_update_trigger ON donors;
CREATE TRIGGER donor_tier_update_trigger
AFTER UPDATE OF donation_points ON donors
FOR EACH ROW
EXECUTE FUNCTION update_donor_tier(); 