# Sending email with Gmail (no domain needed)

This is a stop-gap. Mail comes from your own Gmail address, Gmail limits how much you can send in a day (check Google's current number), and mail from a free address can land in spam. When you own a domain, move to Resend or similar.

## A. Sign-up and password emails (Supabase sends these)

1. Google account, Security, turn on 2-Step Verification.
2. Google account, Security, App passwords. Create one called YOUcart. Copy the 16 letters.
3. Supabase dashboard (LIVE project), Authentication, Emails, SMTP Settings. Turn on custom SMTP.
4. Fill in: sender email = your Gmail address, sender name = YOUcart, host = `smtp.gmail.com`, port = `465`, username = your Gmail address, password = the 16 letters. Save.
5. Authentication, Rate Limits: check the emails-per-hour number is one you are happy with.
6. Send yourself a password-reset email to prove it works.

Never paste the app password in chat or in the code.

## B. Notification emails (orders, fees, messages)

The worker `send-notifications` can now send email, but it has never run against real Gmail. Do this on TEST first.

1. Supabase, Edge Functions, Secrets: add `GMAIL_USER` (the Gmail address), `GMAIL_APP_PASSWORD` (the 16 letters) and `APP_URL` (for TEST `https://youcart-test.vercel.app`, for LIVE `https://youcart-mobile.vercel.app`). `WORKER_SECRET` must already exist.
2. Deploy `send-notifications` and call it every minute with the header `x-worker-secret` (see docs/SCHEDULED_JOBS.md). Push is not running until this is scheduled either.
3. Turn email on: set the platform setting `notifications.email_enabled` to `1`. Until then no email is queued.
4. Only people with a confirmed email address, and email switched on in their notification settings, get email.
5. If Gmail refuses the login the failure shows in the delivery's error text. A full daily quota is retried later, up to the attempt limit.

The code uses port 465 on purpose: I believe Supabase blocks ports 25 and 587 for Edge Functions, but I have not confirmed it.
