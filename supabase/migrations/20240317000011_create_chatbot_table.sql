-- Create chatbot_interactions table
CREATE TABLE IF NOT EXISTS chatbot_interactions (
    id UUID DEFAULT uuid_generate_v4() PRIMARY KEY,
    user_id UUID REFERENCES auth.users(id),
    message TEXT NOT NULL,
    response TEXT NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT TIMEZONE('utc'::text, NOW()) NOT NULL
);

-- Enable RLS
ALTER TABLE chatbot_interactions ENABLE ROW LEVEL SECURITY;

-- Drop existing policies if they exist
DROP POLICY IF EXISTS "Users can view their own interactions" ON chatbot_interactions;
DROP POLICY IF EXISTS "Users can insert their own interactions" ON chatbot_interactions;

-- Create policies
CREATE POLICY "Users can view their own interactions"
    ON chatbot_interactions FOR SELECT
    TO authenticated
    USING (auth.uid() = user_id);

CREATE POLICY "Users can insert their own interactions"
    ON chatbot_interactions FOR INSERT
    TO authenticated
    WITH CHECK (auth.uid() = user_id); 