-- Fix the find_nearby_donors function that has a GROUP BY issue
-- The error was: 'column "rl.latitude" must appear in the GROUP BY clause or be used in an aggregate function'
DROP FUNCTION IF EXISTS find_nearby_donors;

-- Create a new version without the problematic rl.latitude reference
CREATE OR REPLACE FUNCTION find_nearby_donors(
  lat double precision,
  lng double precision,
  radius_km double precision DEFAULT 20
)
RETURNS json
LANGUAGE plpgsql
AS $$
DECLARE
  result json;
BEGIN
  SELECT json_agg(donor_data)
  INTO result
  FROM (
    SELECT json_build_object(
      'id', d.id,
      'user_id', d.user_id,
      'first_name', u.first_name,
      'last_name', u.last_name,
      'blood_type', d.blood_type,
      'phone', u.phone,
      'latitude', d.latitude,
      'longitude', d.longitude,
      'distance', ROUND((6371 * acos(cos(radians(lat)) * cos(radians(d.latitude)) * 
                 cos(radians(d.longitude) - radians(lng)) + 
                 sin(radians(lat)) * sin(radians(d.latitude))))::numeric, 2)
    ) AS donor_data
    FROM donors d
    JOIN users u ON d.user_id = u.id
    WHERE 
      d.latitude IS NOT NULL 
      AND d.longitude IS NOT NULL
      -- Filter donors by proximity
      AND (6371 * acos(cos(radians(lat)) * cos(radians(d.latitude)) * 
           cos(radians(d.longitude) - radians(lng)) + 
           sin(radians(lat)) * sin(radians(d.latitude)))) <= radius_km
      -- Filter by availability status
      AND d.is_available = true
    ORDER BY 
      (6371 * acos(cos(radians(lat)) * cos(radians(d.latitude)) * 
      cos(radians(d.longitude) - radians(lng)) + 
      sin(radians(lat)) * sin(radians(d.latitude)))) ASC
  ) sub;

  -- Return empty array if no results
  RETURN COALESCE(result, '[]'::json);
END;
$$;

-- Ensure the function exists with proper permissions
GRANT EXECUTE ON FUNCTION find_nearby_donors TO service_role, authenticated, anon;

-- Fix the find_nearby_blood_banks function for consistency
DROP FUNCTION IF EXISTS find_nearby_blood_banks;

CREATE OR REPLACE FUNCTION find_nearby_blood_banks(
  lat double precision,
  lng double precision,
  radius_km double precision DEFAULT 20
)
RETURNS json
LANGUAGE plpgsql
AS $$
DECLARE
  result json;
BEGIN
  SELECT json_agg(blood_bank_data)
  INTO result
  FROM (
    SELECT json_build_object(
      'id', bb.id,
      'name', bb.name,
      'address', bb.address,
      'contact_number', bb.contact_number,
      'latitude', bb.latitude,
      'longitude', bb.longitude,
      'distance', ROUND((6371 * acos(cos(radians(lat)) * cos(radians(bb.latitude)) * 
                 cos(radians(bb.longitude) - radians(lng)) + 
                 sin(radians(lat)) * sin(radians(bb.latitude))))::numeric, 2)
    ) AS blood_bank_data
    FROM blood_banks bb
    WHERE 
      bb.latitude IS NOT NULL 
      AND bb.longitude IS NOT NULL
      -- Filter blood banks by proximity
      AND (6371 * acos(cos(radians(lat)) * cos(radians(bb.latitude)) * 
           cos(radians(bb.longitude) - radians(lng)) + 
           sin(radians(lat)) * sin(radians(bb.latitude)))) <= radius_km
    ORDER BY 
      (6371 * acos(cos(radians(lat)) * cos(radians(bb.latitude)) * 
      cos(radians(bb.longitude) - radians(lng)) + 
      sin(radians(lat)) * sin(radians(bb.latitude)))) ASC
  ) sub;

  -- Return empty array if no results
  RETURN COALESCE(result, '[]'::json);
END;
$$;

-- Ensure the function exists with proper permissions
GRANT EXECUTE ON FUNCTION find_nearby_blood_banks TO service_role, authenticated, anon;
