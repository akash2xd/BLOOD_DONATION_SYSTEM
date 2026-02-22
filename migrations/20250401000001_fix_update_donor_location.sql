-- Fix for update_donor_location function that causes 400 Bad Request errors
DROP FUNCTION IF EXISTS update_donor_location;

CREATE OR REPLACE FUNCTION update_donor_location(
  p_donor_id text,
  p_latitude double precision,
  p_longitude double precision,
  p_accuracy double precision DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
BEGIN
  UPDATE donors
  SET
    latitude = p_latitude,
    longitude = p_longitude,
    location_accuracy = p_accuracy,
    updated_at = NOW()
  WHERE
    id = p_donor_id;
END;
$$;

-- Ensure the function exists with proper permissions
GRANT EXECUTE ON FUNCTION update_donor_location TO service_role, authenticated, anon; 