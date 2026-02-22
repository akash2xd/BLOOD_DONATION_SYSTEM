-- Check if we have any hospital donation slots for Monday
SELECT * FROM hospital_donation_slots WHERE day_of_week = 'Monday';

-- Check if we have any hospital donation slots at all
SELECT COUNT(*), day_of_week FROM hospital_donation_slots GROUP BY day_of_week;

-- Show all hospitals that are verified
SELECT id, name, is_license_verified FROM hospitals WHERE is_license_verified = true;

-- Check if our hospital has created any slots
SELECT h.name, hds.* 
FROM hospital_donation_slots hds
JOIN hospitals h ON h.id = hds.hospital_id
ORDER BY h.name, hds.day_of_week, hds.start_time; 