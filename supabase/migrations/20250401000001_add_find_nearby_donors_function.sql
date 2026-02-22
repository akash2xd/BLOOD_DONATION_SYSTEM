-- Create function to find all nearby donors within a radius
CREATE OR REPLACE FUNCTION find_nearby_donors(
  lat NUMERIC,
  lng NUMERIC,
  radius_km NUMERIC DEFAULT 20
)
RETURNS JSON AS $$
BEGIN
  RETURN (
    SELECT json_agg(
      json_build_object(
        'id', d.id,
        'user_id', d.user_id,
        'first_name', d.first_name,
        'last_name', d.last_name,
        'blood_type', d.blood_type,
        'phone', d.phone,
        'latitude', COALESCE(rl.latitude, d.latitude),
        'longitude', COALESCE(rl.longitude, d.longitude),
        'is_available', d.is_available,
        'status', d.status,
        'distance', (
          -- Calculate distance using Haversine formula
          6371 * acos(
            cos(radians(lat)) * 
            cos(radians(COALESCE(rl.latitude, d.latitude))) * 
            cos(radians(COALESCE(rl.longitude, d.longitude)) - radians(lng)) + 
            sin(radians(lat)) * 
            sin(radians(COALESCE(rl.latitude, d.latitude)))
          )
        ),
        'last_updated', COALESCE(rl.last_updated, d.updated_at)
      )
    )
    FROM donors d
    LEFT JOIN realtime_locations rl ON 
      rl.entity_id = d.id AND 
      rl.entity_type = 'donor' AND
      rl.user_id = d.user_id
    WHERE 
      d.is_available = true AND
      d.status = 'active' AND
      (
        -- Use realtime location if available, otherwise fallback to stored coordinates
        (rl.latitude IS NOT NULL AND rl.longitude IS NOT NULL) OR
        (d.latitude IS NOT NULL AND d.longitude IS NOT NULL)
      ) AND
      (
        6371 * acos(
          cos(radians(lat)) * 
          cos(radians(COALESCE(rl.latitude, d.latitude))) * 
          cos(radians(COALESCE(rl.longitude, d.longitude)) - radians(lng)) + 
          sin(radians(lat)) * 
          sin(radians(COALESCE(rl.latitude, d.latitude)))
        )
      ) <= radius_km
    ORDER BY 
      -- Sort by distance
      (
        6371 * acos(
          cos(radians(lat)) * 
          cos(radians(COALESCE(rl.latitude, d.latitude))) * 
          cos(radians(COALESCE(rl.longitude, d.longitude)) - radians(lng)) + 
          sin(radians(lat)) * 
          sin(radians(COALESCE(rl.latitude, d.latitude)))
        )
      ) ASC
    LIMIT 50
  );
END;
$$ LANGUAGE plpgsql;

-- Create function to calculate estimated arrival time between a hospital and donors
CREATE OR REPLACE FUNCTION calculate_estimated_arrival_times(
  hospital_lat NUMERIC,
  hospital_lng NUMERIC,
  donor_ids UUID[]
)
RETURNS JSON AS $$
DECLARE
  result JSON;
BEGIN
  -- We'll calculate an estimated arrival time based on distance
  -- Assuming an average speed of 30 km/h in urban areas
  -- This is a simplified calculation; in a production environment,
  -- you'd use the OLA Distance Matrix API for more accurate results
  WITH donor_distances AS (
    SELECT 
      d.id,
      (
        6371 * acos(
          cos(radians(hospital_lat)) * 
          cos(radians(COALESCE(rl.latitude, d.latitude))) * 
          cos(radians(COALESCE(rl.longitude, d.longitude)) - radians(hospital_lng)) + 
          sin(radians(hospital_lat)) * 
          sin(radians(COALESCE(rl.latitude, d.latitude)))
        )
      ) AS distance_km
    FROM donors d
    LEFT JOIN realtime_locations rl ON 
      rl.entity_id = d.id AND 
      rl.entity_type = 'donor' AND
      rl.user_id = d.user_id
    WHERE d.id = ANY(donor_ids)
  )
  SELECT json_object_agg(
    id,
    json_build_object(
      'distance_km', distance_km,
      'estimated_time_minutes', CEIL(distance_km / 30 * 60), -- Convert to minutes
      'estimated_arrival', to_char(now() + (distance_km / 30 * 60) * interval '1 minute', 'HH24:MI')
    )
  ) INTO result
  FROM donor_distances;
  
  RETURN result;
END;
$$ LANGUAGE plpgsql;

-- Grant execute privileges
GRANT EXECUTE ON FUNCTION find_nearby_donors(NUMERIC, NUMERIC, NUMERIC) TO authenticated;
GRANT EXECUTE ON FUNCTION calculate_estimated_arrival_times(NUMERIC, NUMERIC, UUID[]) TO authenticated; 