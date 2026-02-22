# BLOOD_DONATION_SYSTEM – LifeLink

LifeLink is a comprehensive blood donation management system that connects donors, hospitals, and blood banks to facilitate blood donation and improve the efficiency of the blood supply chain.

## Application Architecture

### Technologies Used
- **Frontend**: React, TypeScript, TailwindCSS, Chakra UI, Framer Motion
- **Backend**: Supabase (PostgreSQL, Functions, RLS Policies)
- **Maps/Location**: OLA Maps API
- **Authentication**: Supabase Auth
- **Storage**: Supabase Storage
- **AI Chatbot**: Groq API with Llama 4 model
- **Deployment**: Vite build system

### Key Features
- User registration and authentication (Donors, Blood Banks, Hospitals)
- Real-time location tracking for finding nearby donors
- Blood donation scheduling system
- Blood bank inventory management
- Emergency blood requests and notifications
- Hospital donation verification
- Donor reward system and achievements
- Community chat for donors and recipients
- Dashboard for each user type
- AI-powered chatbot for user assistance

### Database Schema
The application uses a PostgreSQL database with the following main tables:
- `auth.users` - Core user information
- `donors` - Donor profiles and details
- `blood_banks` - Blood bank information
- `hospitals` - Hospital information
- `blood_inventory` - Blood bank inventory tracking
- `realtime_locations` - Real-time location data
- `emergency_requests` - Emergency blood requests
- `donor_responses` - Responses to emergency requests
- `scheduled_donations` - Scheduled donation appointments
- `hospital_donations` - Donations made at hospitals
- `notifications` - System notifications
- `hospital_donation_slots` - Available slots for donations at hospitals
- `blood_bank_slots` - Available slots for donations at blood banks
- `community_chat` - Community messaging system

## Fixes Implemented

### Database Schema Fixes
1. **Foreign Key Relationships**: Added proper foreign key relationships between auth.users and profile tables (donors, blood_banks, hospitals)
2. **Slot Booking**: Fixed the slot booking system to work correctly across blood banks and hospitals
3. **Scheduled Donations**: Unified the donation scheduling system with a composite_id for unique identification
4. **Day of Week Handling**: Standardized the day_of_week column for consistent slot scheduling
5. **RLS Policies**: Fixed Row Level Security policies to ensure proper data access

### Component Fixes
1. **DonationSlotSelector**: Updated to handle the improved database schema with proper slot selection
2. **DonationFacilityList**: Optimized facility searching with direct day_of_week querying
3. **Slot Availability**: Improved the algorithm to detect and display available slots

## Recent Fixes

### Donation Scheduling Issues
- **Missing `scheduled_time` Column Issue**: Added the `scheduled_time` column to both `hospital_donations` and `scheduled_donations` tables to store the exact time of scheduled donations.
- **Scheduler Error Handling**: Improved error handling in the `schedule_donation` function to provide more user-friendly messages when a donor tries to schedule multiple donations at the same time.
- **Dashboard Time Display**: Fixed the time display in the donor dashboard to correctly show the scheduled time instead of defaulting to 5:30 AM for all appointments.
- **Data Type Consistency**: Made types consistent across the application and ensured compatibility with the database schema.
- **Rescheduling Functionality**: Enhanced the donation rescheduling process to properly cancel the old appointment before creating a new one.
- **Hospital Dashboard Integration**: Fixed scheduled donations not appearing in the hospital dashboard by improving the `get_hospital_scheduled_donations` function to query both `scheduled_donations` and `hospital_donations` tables, and added a trigger to automatically sync between the tables.

### Hospital Dashboard Issues
- **Blood Group Verification Workflow**: Fixed UI issues related to blood test workflows on the hospital dashboard, including hiding the "Add Blood Test" button after verification and properly tracking blood test status in the database.

### Database Migration Issues
- **Foreign Key Constraints**: Fixed issues with slot deletion by properly handling foreign key constraints and creating a safe deletion function.
- **Added `needs_blood_test` Column**: Added a flag to indicate when a donor needs a blood test as part of the donation verification process.
- **Composite ID Handling**: Improved handling of composite IDs in the database to prevent errors and ensure uniqueness.

### Emergency Request Issues
- **Missing `recipient_type` Column**: Added the column to the notifications table and implemented fallback handling in relevant components.
- **UI Issues**: Resolved errors related to donation offers and improved user feedback with loading states and UI updates.

### Scheduling and Emergency Request Fixes

1. **Missing `recipient_type` Column Issue**
   - Created a migration file (`supabase/migrations/20250510000000_fix_scheduler_column_issue.sql`) to add the missing `recipient_type` column to the `notifications` table
   - Added fallback handling in both `SchedulerForm.tsx` and `DonationSchedulerModal.tsx` to work even if the column doesn't exist
   - The migration also includes a trigger to automatically create notifications when new donation schedules are created

2. **Emergency Request UI Issues**
   - Fixed the "request no longer available" error when accepting a donation offer by properly checking the request status
   - Updated the `handleDecline` function in `DonationOfferModal.tsx` to properly update the UI when declining an offer
   - Added loading states to both Accept and Decline buttons to provide better user feedback
   - Added a small delay before page reload to ensure database operations complete and UI updates correctly

3. **Hospital Donation Verification Fix**
   - Fixed the "column reference achievements is ambiguous" error that occurred when verifying donations
   - Created a migration file (`supabase/migrations/20250525000000_fix_verify_hospital_donation_function.sql`) that completely rewrites the `verify_hospital_donation` function
   - The new function uses proper variable scoping and explicit table aliases to avoid any column ambiguity issues
   - Also ensured the function parameters match exactly what the frontend expects to prevent parameter mismatch errors

4. **Blood Group Verification Workflow Improvements**
   - Fixed UI issue where "Add Blood Test" button was still showing after verification
   - Enhanced the Blood Group Verification tab to properly display donors who need blood group verification
   - Added database support for tracking whether a donor needs blood group verification with new `needs_blood_test` columns
   - Created a migration file (`supabase/migrations/20250530000000_add_needs_blood_test_column.sql`) to add and manage these columns
   - Added a database trigger to automatically flag donors who are unsure of their blood type during registration
   - Implemented a dedicated blood test verification workflow in the hospital dashboard

5. **Hospital Dashboard Verification Issue Fix**
   - Fixed the issue where the "Add Blood Test" button was incorrectly appearing after verifying a donation
   - Updated the `verifyDonation` function to properly set the `needs_blood_test` flag based on the donor's blood type
   - Created a new migration file (`supabase/migrations/20250531000000_update_hospital_functions.sql`) to update the `get_hospital_scheduled_donations` function
   - The function now returns the `needs_blood_test` field and properly calculates its value for completed donations
   - Added conditional rendering in the UI to only show the "Add Blood Test" button when a donation truly needs it

6. **Donation Slot Booking and Capacity Management Fix**
   - Fixed the issue where the donation slot booking count was not being updated correctly
   - Added database triggers to automatically update the `booked_count` when donations are scheduled or cancelled
   - Added capacity checks to prevent booking beyond a slot's capacity limit
   - Updated the hospital dashboard to display available slots and a progress bar visualization
   - Created a migration file (`supabase/migrations/20250602000000_fix_donation_slot_booking.sql`) to implement these improvements
   - Added a data cleanup routine that recalculates all slot booking counts based on actual scheduled donations

7. **Donation Scheduling and Slot Selection Fix**
   - Fixed the parameter ordering in the `get_available_slots` function to correctly accept `(p_date, p_facility_id, p_facility_type)`
   - Created a new `schedule_donation` function that correctly handles slot booking and capacity checks
   - Added the missing `composite_id` column to the `scheduled_donations` table
   - Created a new `SchedulerConfirmation` component that simplifies the confirmation flow
   - Fixed the fallback slot fetching logic to work correctly with hospital and blood bank slots
   - Created a migration file (`supabase/migrations/20250605000000_fix_slot_booking_functions.sql`) to implement these improvements
   - Added a new `get_slots_for_date`

## SQL Scripts for Direct Fixes

In some cases, you may need to apply fixes directly to the database without going through migrations. We've provided direct SQL scripts for common issues:

### Fix Scheduled Donations in Hospital Dashboard

If scheduled donations are not showing up in the hospital dashboard, run the `fix_hospital_dashboard_query.sql` script in the Supabase SQL Editor:

```sql
-- Navigate to Supabase Dashboard > SQL Editor
-- Open supabase/direct_sql/fix_hospital_dashboard_query.sql
-- Run the script
```

This script:
- Updates the `get_hospital_scheduled_donations` function to query both `scheduled_donations` and `hospital_donations` tables
- Adds a trigger to automatically sync new scheduled donations to the `hospital_donations` table
- Syncs any existing scheduled donations that are missing from `hospital_donations`
- Adds indexes to improve query performance

## AI Chatbot

The LifeLink application includes an AI-powered chatbot that uses the Groq API with Llama 4 to provide intelligent responses to user queries. The chatbot has knowledge about the website, blood donation process, and can navigate users to relevant pages.

### Setup

1. Set up the environment variable for the Groq API in your `.env` file:
   ```
   VITE_GROQ_API_KEY=your_groq_api_key
   ```

2. The chatbot knowledge is stored in the `chatbot_knowledge` table in the database. This can be set up using either:
   - Migration file: `supabase/migrations/20250501000000_create_chatbot_knowledge_base.sql`
   - Direct SQL script: `supabase/direct_sql/chatbot_knowledge_base_direct.sql` (recommended for quick setup)

3. Run the direct SQL script in the Supabase SQL Editor if you encounter migration issues:
   ```sql
   -- Navigate to the SQL Editor in Supabase Dashboard
   -- Copy and paste the contents of chatbot_knowledge_base_direct.sql
   -- Run the script
   ```

### Knowledge Base Structure

The knowledge base consists of categorized information:
- **overview**: General information about LifeLink
- **features**: Details about specific features of the platform
- **navigation**: Navigation paths within the application
- **faq**: Frequently asked questions about blood donation

Each knowledge entry includes:
- **category**: The type of information (overview, features, faq, etc.)
- **title**: A concise title for the information
- **content**: The detailed information content
- **keywords**: An array of related keywords to improve search relevance

### Updating the Knowledge Base

To update the knowledge base, you can:

1. Insert new records directly in the database:
   ```sql
   INSERT INTO public.chatbot_knowledge (category, title, content, keywords)
   VALUES ('faq', 'New FAQ Item', 'Detailed answer to the FAQ', ARRAY['keyword1', 'keyword2']);
   ```

2. Use the provided chatbotService functions:
   ```typescript
   import { addKnowledge } from '../services/chatbotService';

   await addKnowledge({
     category: 'faq',
     title: 'New FAQ Item',
     content: 'Detailed answer to the FAQ',
     keywords: ['keyword1', 'keyword2']
   });
   ```

3. Create an admin interface to manage the knowledge base (implementation planned for future).

### Functionality

The chatbot can:
- Answer questions based on the knowledge in the database
- Provide context-aware responses using the Groq API
- Navigate users to appropriate pages when navigation intent is detected
- Maintain conversation context for better responses
- Display a typing indicator while generating responses

### Implementation Architecture

The AI chatbot implementation includes:

1. **Database Components**:
   - `chatbot_knowledge` table for storing knowledge
   - `search_chatbot_knowledge` function for semantic search of relevant knowledge

2. **Backend Services**:
   - `groqService.ts`: Handles direct interaction with the Groq API
   - `chatbotService.ts`: Provides higher-level functions for knowledge management and response generation

3. **Frontend Components**:
   - `Chatbot.tsx`: Main UI component with chat interface
   - `AIChatbot.tsx`: Wrapper component for integration with the app

4. **Navigation Detection**:
   - Analyzes responses for navigation intent
   - Extracts page paths from responses
   - Automatically redirects users to relevant pages when appropriate

### Extending the Chatbot

To extend the chatbot's capabilities:

1. **Add More Knowledge**: 
   - Insert more entries into the knowledge base to cover additional topics
   - Organize knowledge with appropriate categories and keywords

2. **Customize System Prompts**:
   - Modify the system messages in `groqService.ts` to adjust the bot's personality or behavior

3. **Enhance Navigation**:
   - Update the navigation patterns in `checkForNavigation()` to handle more navigation scenarios
   - Add new path mappings for additional pages

4. **Track User Interactions**:
   - Optionally store chat interactions in a `chatbot_interactions` table
   - Use this data to improve the knowledge base over time
