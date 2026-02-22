-- Fix the issue with test data insertion that has NULL user_id values
-- This migration ensures that test data is only inserted when valid users exist

-- First, check if we have any auth.users before attempting to insert test data
DO $$
DECLARE
    user_count INTEGER;
BEGIN
    -- Get the count of users in auth.users
    SELECT COUNT(*) INTO user_count FROM auth.users;
    
    -- Only proceed with inserting test data if we have at least one user
    IF user_count > 0 THEN
        -- Insert a test profile if it doesn't exist
        INSERT INTO profiles (id, full_name, blood_type)
        SELECT 
            id,
            'Test User',
            'A-'
        FROM auth.users 
        ORDER BY created_at
        LIMIT 1
        ON CONFLICT (id) DO UPDATE 
        SET full_name = 'Test User',
            blood_type = 'A-';

        -- Insert the location data with a valid user_id
        INSERT INTO user_locations (user_id, blood_type, latitude, longitude, is_available)
        SELECT 
            id,
            'A-',
            22.480174,
            88.333638,
            true
        FROM auth.users 
        ORDER BY created_at
        LIMIT 1
        ON CONFLICT (user_id) DO UPDATE 
        SET blood_type = 'A-',
            latitude = 22.480174,
            longitude = 88.333638,
            is_available = true;
            
        -- If the donors table exists, ensure we have a donor record for the test user
        IF EXISTS (SELECT 1 FROM information_schema.tables WHERE table_name = 'donors') THEN
            INSERT INTO donors (user_id, first_name, last_name, date_of_birth, blood_type, gender, phone, address)
            SELECT 
                id,
                'Test',
                'User',
                '1990-01-01'::date,
                'A-',
                'Male',
                '1234567890',
                'Test Address'
            FROM auth.users
            ORDER BY created_at
            LIMIT 1
            ON CONFLICT (user_id) DO UPDATE 
            SET first_name = 'Test',
                last_name = 'User',
                blood_type = 'A-';
        END IF;
    END IF;
END $$; 