# How to Fix Database Issues in LifeLink

This document provides instructions on how to fix database issues that might be preventing donation scheduling from working properly in the LifeLink application.

## Issue: Column "recipient_type" of relation "notifications" does not exist

When trying to schedule blood donations, you might encounter an error in the browser console:
```
Error creating schedule: {code: '42703', details: null, hint: null, message: 'column "recipient_type" of relation "notifications" does not exist'}
```

## Solution

We have provided three different methods to fix this issue:

### Method 1: Using the Supabase Dashboard SQL Editor (Recommended)

1. Log in to your Supabase Dashboard
2. Navigate to the SQL Editor
3. Create a new query
4. Copy and paste the contents of the `fix_database.sql` file
5. Run the SQL query
6. Refresh your LifeLink application

### Method 2: Using Migrations with Supabase CLI

If you have the Supabase CLI installed, you can apply the migrations directly:

```bash
# Navigate to your project directory
cd your-project-directory

# Apply the migrations
npx supabase db push
```

The migration files `20250503000000_fix_notifications_and_schedules.sql` and `20250504000000_fix_donation_schedules.sql` will be automatically applied.

### Method 3: Apply the Code Changes

We have already fixed the code to work with or without the recipient_type column:

1. The `SchedulerForm.tsx` component no longer attempts to use the recipient_type field directly
2. Instead, it stores this information in the data JSON field as recipient_info
3. This approach works regardless of whether the recipient_type column exists or not

## Verifying the Fix

After applying one of the fixes above, you should be able to:

1. Accept donation offers
2. Schedule donations
3. See scheduled donations in the donor's profile
4. Receive notifications about scheduled donations

## Additional Information

The database schema issues were caused by inconsistencies between migration files. Some migrations attempted to add the recipient_type column, while others assumed it already existed. Our fix ensures that:

1. The required columns exist in the tables
2. Row Level Security (RLS) policies are properly set up 
3. The code can handle both cases (with or without the recipient_type column)

If you continue to experience issues, please apply Method 1 as it provides the most comprehensive fix. 