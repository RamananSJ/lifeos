-- Runs the send-reminders function every minute. Run after deploying the function.
-- Replace YOUR_PROJECT_REF and YOUR_CRON_SECRET in the SQL Editor only. Do not save real values in this file.

create extension if not exists pg_cron;
create extension if not exists pg_net;

select cron.schedule(
  'lifeos-reminders',
  '* * * * *',
  $$
  select net.http_post(
    url := 'https://YOUR_PROJECT_REF.supabase.co/functions/v1/send-reminders',
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-cron-secret', 'YOUR_CRON_SECRET'),
    body := '{}'::jsonb
  );
  $$
);

-- To stop reminders: select cron.unschedule('lifeos-reminders');
