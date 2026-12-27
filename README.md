# lifeos
Personal Life Management Assistant – A mobile application for managing tasks, reminders, notes, finances and everyday activities.


LifeOS runs as a web app: Flutter Web on GitHub Pages, with Supabase for login, data and reminders. See [docs/SETUP.md](docs/SETUP.md) to set it up.

```powershell
flutter run -d chrome --web-port 5000 --dart-define-from-file=env.json
```

| Folder | Contents |
|---|---|
| `lib/app` | Startup, theme, navigation |
| `lib/core` | Data, money and repeat rules, reminders, quick capture |
| `lib/features` | Screens |
| `lib/shared` | Reusable widgets |
| `supabase` | Database schema and the reminder function |
