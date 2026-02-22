-- Fix for find_nearby_donors function with GROUP BY issue
DROP FUNCTION IF EXISTS find_nearby_donors;

CREATE OR REPLACE FUNCTION find_nearby_donors(
  lat double precision,
  lng double precision,
  radius_km double precision DEFAULT 20
)
RETURNS SETOF json
LANGUAGE plpgsql
AS $$
BEGIN
  RETURN QUERY
  WITH nearby_donors AS (
    SELECT
      d.id,
      d.user_id,
      u.first_name,
      u.last_name,
      d.blood_type,
      u.phone,
      d.latitude,
      d.longitude,
      -- Calculate distance using the Haversine formula
      (6371 * acos(cos(radians(lat)) * cos(radians(d.latitude)) * cos(radians(d.longitude) - radians(lng)) + sin(radians(lat)) * sin(radians(d.latitude)))) AS distance
    FROM
      donors d
    JOIN
      users u ON d.user_id = u.id
    WHERE
      d.latitude IS NOT NULL AND d.longitude IS NOT NULL
      -- Filter donors by proximity
      AND (6371 * acos(cos(radians(lat)) * cos(radians(d.latitude)) * cos(radians(d.longitude) - radians(lng)) + sin(radians(lat)) * sin(radians(d.latitude)))) <= radius_km
      -- Filter by availability status
      AND d.is_available = true
  )
  SELECT
    json_agg(
      json_build_object(
        'id', id,
        'user_id', user_id,
        'first_name', first_name,
        'last_name', last_name,
        'blood_type', blood_type,
        'phone', phone,
        'latitude', latitude,
        'longitude', longitude,
        'distance', ROUND(distance::numeric, 2)
      )
    )
  FROM
    nearby_donors
  ORDER BY
    distance ASC;
END;
$$;

-- Ensure the function exists with proper permissions
GRANT EXECUTE ON FUNCTION find_nearby_donors TO service_role, authenticated, anon;

-- Fix for find_nearby_blood_banks function with similar issue
DROP FUNCTION IF EXISTS find_nearby_blood_banks;

CREATE OR REPLACE FUNCTION find_nearby_blood_banks(
  lat double precision,
  lng double precision,
  radius_km double precision DEFAULT 20
)
RETURNS SETOF blood_banks
LANGUAGE plpgsql
AS $$
BEGIN
  RETURN QUERY
  SELECT
    bb.*,
    -- Calculate distance using the Haversine formula
    (6371 * acos(cos(radians(lat)) * cos(radians(bb.latitude)) * cos(radians(bb.longitude) - radians(lng)) + sin(radians(lat)) * sin(radians(bb.latitude)))) AS distance
  FROM
    blood_banks bb
  WHERE
    bb.latitude IS NOT NULL AND bb.longitude IS NOT NULL
    -- Filter blood banks by proximity
    AND (6371 * acos(cos(radians(lat)) * cos(radians(bb.latitude)) * cos(radians(bb.longitude) - radians(lng)) + sin(radians(lat)) * sin(radians(bb.latitude)))) <= radius_km
  ORDER BY
    distance ASC;
END;
$$;

-- Ensure the function exists with proper permissions
GRANT EXECUTE ON FUNCTION find_nearby_blood_banks TO service_role, authenticated, anon;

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

-- Fix for calculate_estimated_arrival_times function
DROP FUNCTION IF EXISTS calculate_estimated_arrival_times;

CREATE OR REPLACE FUNCTION calculate_estimated_arrival_times(
  hospital_lat double precision,
  hospital_lng double precision,
  donor_ids text[]
)
RETURNS json
LANGUAGE plpgsql
AS $$
DECLARE
  result json;
BEGIN
  WITH donor_locations AS (
    SELECT
      d.id AS donor_id,
      d.latitude,
      d.longitude,
      -- Calculate distance using the Haversine formula (in km)
      (6371 * acos(cos(radians(hospital_lat)) * cos(radians(d.latitude)) * cos(radians(d.longitude) - radians(hospital_lng)) + sin(radians(hospital_lat)) * sin(radians(d.latitude)))) AS distance
    FROM
      donors d
    WHERE
      d.id = ANY(donor_ids)
      AND d.latitude IS NOT NULL AND d.longitude IS NOT NULL
  ),
  estimated_times AS (
    SELECT
      donor_id,
      distance,
      -- Estimate travel time (assuming average speed of 20 km/h in city traffic)
      ROUND((distance / 20) * 60) AS minutes,
      -- Format estimated arrival time
      to_char(now() + ((distance / 20) * interval '1 hour'), 'HH24:MI') AS arrival_time
    FROM
      donor_locations
  )
  SELECT
    json_object_agg(
      donor_id,
      json_build_object(
        'estimated_time_minutes', minutes,
        'estimated_arrival', arrival_time
      )
    ) INTO result
  FROM
    estimated_times;

  RETURN COALESCE(result, '{}'::json);
END;
$$;

-- Ensure the function exists with proper permissions
GRANT EXECUTE ON FUNCTION calculate_estimated_arrival_times TO service_role, authenticated, anon;
