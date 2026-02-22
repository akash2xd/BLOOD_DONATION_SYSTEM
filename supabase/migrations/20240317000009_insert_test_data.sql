-- NOTE: This has been superseded by the 20250401001700_fix_test_data_insertion.sql migration
-- This migration is kept for historical purposes but won't insert any data

/*
-- First, let's insert a test profile if it doesn't exist
INSERT INTO profiles (id, full_name, blood_type)
SELECT 
    id,
    'Test User',
    'A-'
FROM auth.users 
LIMIT 1
ON CONFLICT (id) DO UPDATE 
SET full_name = 'Test User',
    blood_type = 'A-';

-- Then, let's insert the location data
INSERT INTO user_locations (user_id, blood_type, latitude, longitude, is_available)
SELECT 
    id,
    'A-',
    22.480174,
    88.333638,
    true
FROM auth.users 
LIMIT 1
ON CONFLICT (user_id) DO UPDATE 
SET blood_type = 'A-',
    latitude = 22.480174,
    longitude = 88.333638,
    is_available = true;

-- Let's verify the data
SELECT 
    p.full_name,
    p.blood_type as profile_blood_type,
    ul.blood_type as location_blood_type,
    ul.latitude,
    ul.longitude,
    ul.is_available
FROM profiles p
JOIN user_locations ul ON ul.user_id = p.id;

-- Test the function
SELECT find_matching_donors('A-', 22.480174, 88.333638, 10); 
*/ 