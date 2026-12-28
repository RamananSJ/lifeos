# Set up LifeOS

Do steps 1 to 3 to use LifeOS on your computer, step 4 to put it on your phone, and step 5 for reminders.

## 1. Create the database

1. Create a free project at [supabase.com](https://supabase.com). Choose the region nearest you.
2. Open **SQL Editor**, paste all of [`supabase/schema.sql`](../supabase/schema.sql) and run it.
3. In the project's API settings, copy the **Project URL** and the **publishable key** (older projects call it the `anon` key).

The publishable key is meant to be public. Database rules limit each account to its own records.

> Never put the `service_role` key, a secret key or the database password in this project, on GitHub or in a chat.

## 2. Add your settings

Copy `env.example.json` to `env.json` and fill in the first two values. Git ignores `env.json`.

```powershell
Copy-Item env.example.json env.json
```

## 3. Run it

```powershell
flutter run -d chrome --web-port 5000 --dart-define-from-file=env.json
```

In Supabase, open **Authentication > URL Configuration** and set the **Site URL** to `http://localhost:5000` for now. Then create your account in LifeOS and confirm it from the email.

After that, turn off new sign-ups in Supabase's authentication settings, so nobody else can register.

## 4. Put it on your phone

1. Push the project to a GitHub repository. GitHub Pages is free for public repositories.
2. In the repository, open **Settings > Secrets and variables > Actions > Variables** and add `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY`. Add `VAPID_PUBLIC_KEY` too if you have done step 5.
3. Open **Settings > Pages** and set **Source** to **GitHub Actions**.
4. Open **Actions > Deploy to GitHub Pages > Run workflow**. Later pushes to `main` deploy automatically.
5. In Supabase, set the **Site URL** to `https://YOUR_NAME.github.io/YOUR_REPO/`. Add `http://localhost:5000` under **Redirect URLs** if you still run it locally.
6. Open the address on your phone and add it to the Home Screen: **Share > Add to Home Screen** on iPhone, or the browser menu on Android.

## 5. Turn on reminders

1. Generate notification keys. This needs Node.js.

   ```powershell
   npx web-push generate-vapid-keys
   ```

2. Generate a random value for `CRON_SECRET`:

   ```powershell
   node -e "console.log(require('crypto').randomBytes(32).toString('hex'))"
   ```

3. In Supabase, open **Edge Functions** and create a function named `send-reminders`. Paste in [`index.ts`](../supabase/functions/send-reminders/index.ts), turn **Verify JWT** off and deploy. The function checks `CRON_SECRET` itself.
4. Add these secrets for Edge Functions:

   | Name | Value |
   |---|---|
   | `VAPID_SUBJECT` | `mailto:` followed by your email address |
   | `VAPID_PUBLIC_KEY` | The public key from step 1 |
   | `VAPID_PRIVATE_KEY` | The private key from step 1 |
   | `CRON_SECRET` | The value from step 2 |

5. Paste [`supabase/cron.sql`](../supabase/cron.sql) into the **SQL Editor**, replace the two `YOUR_` values there and run it. Do not save the real values in the file.
6. Put the public key in `env.json` and in the GitHub variable `VAPID_PUBLIC_KEY`, then run or deploy again.
7. In LifeOS on your phone, open **Settings > Reminders**, turn on **Notifications** and choose **Send a test**. On iPhone, open LifeOS from the Home Screen first.

If the test does not arrive within two minutes, check the function's logs in Supabase.

## Updating to version 2

Do these in order. The new app needs the new tables.

1. In LifeOS, make a backup from **Settings > Backup and export**.
2. Paste all of [`supabase/schema.sql`](../supabase/schema.sql) into the Supabase **SQL Editor** and run it. It adds what is missing and deletes nothing.
3. Push the code to `main` to deploy it.
4. If you use reminders, paste [`index.ts`](../supabase/functions/send-reminders/index.ts) into the `send-reminders` function again and deploy it.

## Good to know

- LifeOS needs an internet connection.
- Supabase can pause a free project after about a week without activity. You can resume it from the dashboard.
- Free projects may not include downloadable backups. Use **Settings > Backup and export** regularly.
- The diary is encrypted with its own passphrase, which cannot be recovered. Back up the passphrase somewhere safe.
- Locked notes are hidden behind your password in the app. They are not separately encrypted in the database.
