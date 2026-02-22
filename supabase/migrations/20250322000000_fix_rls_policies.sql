-- Drop existing policies if they exist
DROP POLICY IF EXISTS "Users can update emergency requests" ON public.emergency_requests;
DROP POLICY IF EXISTS "Users can update their own emergency requests" ON public.emergency_requests;
DROP POLICY IF EXISTS "Users can update donor responses" ON public.donor_responses;
DROP POLICY IF EXISTS "Users can update their own donor responses" ON public.donor_responses;

-- Create policies for emergency_requests
CREATE POLICY "Users can update emergency requests"
    ON public.emergency_requests
    FOR UPDATE
    TO authenticated
    USING (
        user_id = auth.uid() OR
        EXISTS (
            SELECT 1 FROM public.donor_responses
            WHERE donor_responses.request_id = emergency_requests.id
            AND donor_responses.donor_id IN (
                SELECT id FROM public.donors WHERE user_id = auth.uid()
            )
        )
    )
    WITH CHECK (
        user_id = auth.uid() OR
        EXISTS (
            SELECT 1 FROM public.donor_responses
            WHERE donor_responses.request_id = emergency_requests.id
            AND donor_responses.donor_id IN (
                SELECT id FROM public.donors WHERE user_id = auth.uid()
            )
        )
    );

-- Create policies for donor_responses
CREATE POLICY "Users can update donor responses"
    ON public.donor_responses
    FOR UPDATE
    TO authenticated
    USING (
        EXISTS (
            SELECT 1 FROM public.emergency_requests
            WHERE emergency_requests.id = donor_responses.request_id
            AND emergency_requests.user_id = auth.uid()
        ) OR
        donor_id IN (
            SELECT id FROM public.donors WHERE user_id = auth.uid()
        )
    )
    WITH CHECK (
        EXISTS (
            SELECT 1 FROM public.emergency_requests
            WHERE emergency_requests.id = donor_responses.request_id
            AND emergency_requests.user_id = auth.uid()
        ) OR
        donor_id IN (
            SELECT id FROM public.donors WHERE user_id = auth.uid()
        )
    ); 