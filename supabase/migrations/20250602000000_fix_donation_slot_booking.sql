-- Fix for hospital donation slot booking counts

-- Create a function to update slot booking counts
CREATE OR REPLACE FUNCTION update_donation_slot_booking_count()
RETURNS TRIGGER AS $$
DECLARE
  v_capacity INTEGER;
  v_current_booked INTEGER;
BEGIN
  -- If a donation is being created or its status is changing
  IF TG_OP = 'INSERT' OR (TG_OP = 'UPDATE' AND OLD.status != NEW.status) THEN
    -- For new scheduled donations or when changing status to scheduled
    IF (TG_OP = 'INSERT' AND NEW.status = 'scheduled') OR 
       (TG_OP = 'UPDATE' AND NEW.status = 'scheduled' AND OLD.status != 'scheduled') THEN
      -- Check if we're at capacity first
      SELECT capacity, COALESCE(booked_count, 0) 
      INTO v_capacity, v_current_booked
      FROM hospital_donation_slots
      WHERE id = NEW.slot_id;

      IF v_current_booked >= v_capacity THEN
        RAISE EXCEPTION 'This slot is already at full capacity';
      END IF;
      
      -- Increment the booked count for the slot
      UPDATE hospital_donation_slots
      SET booked_count = COALESCE(booked_count, 0) + 1
      WHERE id = NEW.slot_id;
    
    -- When cancelling a scheduled donation
    ELSIF TG_OP = 'UPDATE' AND OLD.status = 'scheduled' AND NEW.status != 'scheduled' THEN
      -- Decrement the booked count for the slot
      UPDATE hospital_donation_slots
      SET booked_count = GREATEST(COALESCE(booked_count, 0) - 1, 0)
      WHERE id = OLD.slot_id;
    END IF;
  
  -- When a donation is deleted
  ELSIF TG_OP = 'DELETE' AND OLD.status = 'scheduled' THEN
    -- Decrement the booked count for the slot
    UPDATE hospital_donation_slots
    SET booked_count = GREATEST(COALESCE(booked_count, 0) - 1, 0)
    WHERE id = OLD.slot_id;
  END IF;
  
  -- Return the appropriate record based on operation
  IF TG_OP = 'DELETE' THEN
    RETURN OLD;
  ELSE
    RETURN NEW;
  END IF;
END;
$$ LANGUAGE plpgsql;

-- Create triggers for hospital_donations table
DROP TRIGGER IF EXISTS update_slot_booking_count_insert ON hospital_donations;
CREATE TRIGGER update_slot_booking_count_insert
AFTER INSERT ON hospital_donations
FOR EACH ROW
WHEN (NEW.slot_id IS NOT NULL)
EXECUTE FUNCTION update_donation_slot_booking_count();

DROP TRIGGER IF EXISTS update_slot_booking_count_update ON hospital_donations;
CREATE TRIGGER update_slot_booking_count_update
AFTER UPDATE OF status ON hospital_donations
FOR EACH ROW
WHEN (NEW.slot_id IS NOT NULL OR OLD.slot_id IS NOT NULL)
EXECUTE FUNCTION update_donation_slot_booking_count();

DROP TRIGGER IF EXISTS update_slot_booking_count_delete ON hospital_donations;
CREATE TRIGGER update_slot_booking_count_delete
AFTER DELETE ON hospital_donations
FOR EACH ROW
WHEN (OLD.slot_id IS NOT NULL)
EXECUTE FUNCTION update_donation_slot_booking_count();

-- Add default booked_count of 0 to any slots missing it
UPDATE hospital_donation_slots
SET booked_count = 0
WHERE booked_count IS NULL;

-- Fix existing slots counts by recalculating based on actual bookings
DO $$
DECLARE
  slot_record RECORD;
BEGIN
  -- For each slot, update the count based on actual scheduled donations
  FOR slot_record IN SELECT id FROM hospital_donation_slots LOOP
    UPDATE hospital_donation_slots
    SET booked_count = (
      SELECT COUNT(*) 
      FROM hospital_donations 
      WHERE slot_id = slot_record.id AND status = 'scheduled'
    )
    WHERE id = slot_record.id;
  END LOOP;
END $$; 