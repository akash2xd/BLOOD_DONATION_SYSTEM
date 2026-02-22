-- Drop existing table and policies
DROP TABLE IF EXISTS public.chat_messages CASCADE;
DROP FUNCTION IF EXISTS get_user_details CASCADE;

-- Create chat_messages table
CREATE TABLE public.chat_messages (
    id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
    user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
    message TEXT NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL,
    user_name TEXT NOT NULL,
    user_avatar TEXT
);

-- Enable Row Level Security (RLS)
ALTER TABLE public.chat_messages ENABLE ROW LEVEL SECURITY;

-- Create policies
CREATE POLICY "Users can view all messages"
    ON public.chat_messages
    FOR SELECT
    TO authenticated
    USING (true);

CREATE POLICY "Users can insert their own messages"
    ON public.chat_messages
    FOR INSERT
    TO authenticated
    WITH CHECK (auth.uid() = user_id);

-- Create index for better query performance
CREATE INDEX chat_messages_created_at_idx ON public.chat_messages(created_at);
CREATE INDEX chat_messages_user_id_idx ON public.chat_messages(user_id);

-- Create function to get user details
CREATE OR REPLACE FUNCTION get_user_details(user_id UUID)
RETURNS TABLE (
  full_name TEXT,
  avatar_url TEXT
) AS $$
BEGIN
  RETURN QUERY
  SELECT 
    COALESCE(profiles.full_name, 'Anonymous'),
    COALESCE(profiles.avatar_url, '')
  FROM profiles
  WHERE profiles.id = user_id;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER; 