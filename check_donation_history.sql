-- Script to check the exact structure of the donation_history table
-- Run this in Supabase SQL Editor to understand the table structure

-- Check columns in donation_history table
SELECT 
  column_name, 
  data_type, 
  is_nullable 
FROM 
  information_schema.columns 
WHERE 
  table_name = 'donation_history' 
  AND table_schema = 'public'
ORDER BY 
  ordinal_position; 