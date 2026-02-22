-- Fix for hospital donation slot deletion with existing donations

-- Step 1: Create a function to safely delete slots with existing donations
CREATE OR REPLACE FUNCTION safe_delete_donation_slot(
  p_slot_id UUID,
  p_handle_existing BOOLEAN DEFAULT FALSE -- Set to true to cascade delete or update existing donations
)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  v_existing_donations INTEGER;
  v_updated_donations INTEGER := 0;
BEGIN
  -- Check if there are existing donations for this slot
  SELECT COUNT(*) INTO v_existing_donations
  FROM hospital_donations
  WHERE slot_id = p_slot_id;
  
  -- If there are existing donations
  IF v_existing_donations > 0 THEN
    -- If user chose to handle existing donations
    IF p_handle_existing THEN
      -- For completed/verified donations, just set slot_id to NULL
      UPDATE hospital_donations
      SET slot_id = NULL
      WHERE slot_id = p_slot_id 
      AND status IN ('completed', 'confirmed');
      
      GET DIAGNOSTICS v_updated_donations = ROW_COUNT;
      
      -- For pending or scheduled donations, cancel them
      UPDATE hospital_donations
      SET 
        slot_id = NULL,
        status = 'cancelled',
        notes = COALESCE(notes, '') || E'\nCancelled due to slot deletion'
      WHERE slot_id = p_slot_id 
      AND status IN ('scheduled', 'pending');
      
      GET DIAGNOSTICS v_updated_donations = v_updated_donations + ROW_COUNT;
      
      -- Now delete the slot
      DELETE FROM hospital_donation_slots
      WHERE id = p_slot_id;
      
      RETURN TRUE;
    ELSE
      -- User chose not to handle existing donations
      RETURN FALSE;
    END IF;
  ELSE
    -- No existing donations, safe to delete
    DELETE FROM hospital_donation_slots
    WHERE id = p_slot_id;
    
    RETURN TRUE;
  END IF;
END;
$$;

-- Grant execute permissions
GRANT EXECUTE ON FUNCTION safe_delete_donation_slot(UUID, BOOLEAN) TO authenticated;

-- Fix foreign key constraint to set NULL on delete
DO $$
BEGIN
  -- First check if the constraint exists
  IF EXISTS (
    SELECT 1 FROM pg_constraint 
    WHERE conname = 'hospital_donations_slot_id_fkey'
  ) THEN
    -- Drop existing constraint
    ALTER TABLE hospital_donations
    DROP CONSTRAINT hospital_donations_slot_id_fkey;
    
    -- Add new constraint with ON DELETE SET NULL
    ALTER TABLE hospital_donations
    ADD CONSTRAINT hospital_donations_slot_id_fkey
    FOREIGN KEY (slot_id) REFERENCES hospital_donation_slots(id)
    ON DELETE SET NULL;
    
    RAISE NOTICE 'Updated foreign key constraint to SET NULL on delete';
  ELSE
    RAISE NOTICE 'Constraint hospital_donations_slot_id_fkey not found, no action needed';
  END IF;
END
$$; 