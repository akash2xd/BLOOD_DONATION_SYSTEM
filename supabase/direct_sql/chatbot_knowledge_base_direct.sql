-- Direct SQL file for setting up the chatbot knowledge base
-- Run this in the Supabase SQL Editor if you encounter migration issues

-- Create chatbot_knowledge table for AI chatbot data
CREATE TABLE IF NOT EXISTS public.chatbot_knowledge (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    category TEXT NOT NULL,
    title TEXT NOT NULL,
    content TEXT NOT NULL,
    keywords TEXT[],
    created_at TIMESTAMP WITH TIME ZONE DEFAULT now(),
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT now()
);

-- Enable Row Level Security
ALTER TABLE public.chatbot_knowledge ENABLE ROW LEVEL SECURITY;

-- Create policies
DROP POLICY IF EXISTS "Everyone can read chatbot knowledge" ON public.chatbot_knowledge;
CREATE POLICY "Everyone can read chatbot knowledge"
    ON public.chatbot_knowledge
    FOR SELECT
    TO authenticated
    USING (true);

-- Grant access to the service role
DROP POLICY IF EXISTS "Service role can modify chatbot knowledge" ON public.chatbot_knowledge;
CREATE POLICY "Service role can modify chatbot knowledge"
    ON public.chatbot_knowledge
    FOR ALL
    TO service_role
    USING (true)
    WITH CHECK (true);

-- Add index for faster queries
DROP INDEX IF EXISTS idx_chatbot_knowledge_category;
CREATE INDEX idx_chatbot_knowledge_category ON public.chatbot_knowledge(category);

DROP INDEX IF EXISTS idx_chatbot_knowledge_keywords;
CREATE INDEX idx_chatbot_knowledge_keywords ON public.chatbot_knowledge USING GIN(keywords);

-- Function for searching chatbot knowledge
CREATE OR REPLACE FUNCTION search_chatbot_knowledge(search_query TEXT)
RETURNS TABLE (
    id UUID,
    category TEXT,
    title TEXT,
    content TEXT,
    relevance FLOAT
) AS $$
BEGIN
    RETURN QUERY
    SELECT 
        ck.id,
        ck.category,
        ck.title,
        ck.content,
        -- Calculate relevance based on exact matches in title, content, and keywords
        (
            CASE WHEN ck.title ILIKE '%' || search_query || '%' THEN 4 ELSE 0 END +
            CASE WHEN ck.content ILIKE '%' || search_query || '%' THEN 2 ELSE 0 END +
            CASE WHEN EXISTS (
                SELECT 1 FROM unnest(ck.keywords) keyword
                WHERE keyword ILIKE '%' || search_query || '%'
            ) THEN 3 ELSE 0 END
        )::FLOAT AS relevance
    FROM 
        public.chatbot_knowledge ck
    WHERE
        ck.title ILIKE '%' || search_query || '%' OR
        ck.content ILIKE '%' || search_query || '%' OR
        EXISTS (
            SELECT 1 FROM unnest(ck.keywords) keyword
            WHERE keyword ILIKE '%' || search_query || '%'
        )
    ORDER BY 
        relevance DESC;
END;
$$ LANGUAGE plpgsql;

-- Grant access to authenticated users
GRANT EXECUTE ON FUNCTION search_chatbot_knowledge(TEXT) TO authenticated;

-- Clear existing data if needed
-- TRUNCATE TABLE public.chatbot_knowledge;

-- Insert core website knowledge
INSERT INTO public.chatbot_knowledge (category, title, content, keywords) 
VALUES
-- Website Overview
('overview', 'LifeLink Overview', 
'LifeLink is a comprehensive blood donation management system that connects donors, hospitals, and blood banks to facilitate blood donation and improve the efficiency of the blood supply chain.', 
ARRAY['overview', 'about', 'introduction', 'lifelink']),

-- Features
('features', 'User Registration', 
'LifeLink supports registration for donors, hospitals, and blood banks with different dashboards and capabilities for each user type.', 
ARRAY['registration', 'signup', 'account', 'profile']),

('features', 'Blood Donation Scheduling', 
'Donors can schedule blood donations at hospitals or blood banks. The system prevents scheduling conflicts and manages donation slots efficiently.', 
ARRAY['schedule', 'appointment', 'booking', 'donation', 'slot']),

('features', 'Emergency Blood Requests', 
'Users can submit emergency blood requests that notify nearby donors with matching blood types. Real-time location tracking helps connect donors to those in need quickly.', 
ARRAY['emergency', 'urgent', 'request', 'critical']),

('features', 'Hospital Verification', 
'Hospitals can verify donations and record blood test results. The system tracks donation history and updates donor eligibility status.', 
ARRAY['verify', 'hospital', 'confirmation', 'blood test']),

('features', 'Blood Bank Inventory', 
'Blood banks can manage their inventory, tracking available units by blood type and updating in real-time as donations are processed.', 
ARRAY['inventory', 'blood bank', 'units', 'stock']),

('features', 'Donor Rewards', 
'Donors earn points and achievements for donations, encouraging regular participation and community engagement.', 
ARRAY['rewards', 'points', 'achievements', 'recognition']),

('features', 'Community Chat', 
'Users can communicate with each other through an integrated chat system, fostering community support and coordination.', 
ARRAY['chat', 'message', 'community', 'communication']),

-- Navigation
('navigation', 'Main Navigation', 
'The main navigation paths in LifeLink include:
/dashboard - User dashboard specific to account type
/emergency - Submit emergency blood requests
/find-donors - Find blood donors near you
/donation-camps - View blood donation camps
/schedule-donation - Schedule a blood donation
/community-chat - Access the community chat
/about - Learn about LifeLink
/how-it-works - Learn how the platform works', 
ARRAY['navigation', 'menu', 'paths', 'links']),

-- FAQs
('faq', 'Eligibility Requirements', 
'To be eligible for blood donation, you generally need to:
- Be at least 18 years old
- Weigh at least 50kg
- Be in good health
- Have not donated in the last 3 months
- Have hemoglobin levels above 12.5g/dl
For specific eligibility criteria, please consult with a healthcare professional.', 
ARRAY['eligible', 'requirements', 'criteria', 'qualify']),

('faq', 'Blood Type Compatibility', 
'Different blood types can donate to specific recipients:
- O- can donate to all blood types (universal donor)
- O+ can donate to O+, A+, B+, AB+
- A- can donate to A-, A+, AB-, AB+
- A+ can donate to A+, AB+
- B- can donate to B-, B+, AB-, AB+
- B+ can donate to B+, AB+
- AB- can donate to AB-, AB+
- AB+ can only donate to AB+ (universal recipient)', 
ARRAY['blood type', 'compatibility', 'donate', 'recipient']),

('faq', 'Donation Preparation', 
'To prepare for blood donation:
1. Get enough sleep
2. Eat a healthy meal within 3 hours of donation
3. Drink plenty of water
4. Avoid fatty foods
5. Bring valid ID and list of medications
6. Wear comfortable clothing', 
ARRAY['prepare', 'preparation', 'before donation', 'tips']),

('faq', 'Donation Process', 
'The donation process takes about 10-15 minutes. After registration and a brief health check, a sterile needle is used to draw blood. The entire visit, including registration and recovery time, typically takes about an hour.', 
ARRAY['process', 'procedure', 'how long', 'during donation']),

('faq', 'After Donation Care', 
'After donating blood:
1. Drink extra fluids for the next 24-48 hours
2. Avoid strenuous physical activity for 24 hours
3. If you feel dizzy, lie down with your feet elevated
4. Keep the bandage on for at least 4 hours
5. Avoid alcohol for 24 hours
6. Eat iron-rich foods to help your body replace the lost red blood cells', 
ARRAY['after donation', 'care', 'recovery', 'post-donation']); 