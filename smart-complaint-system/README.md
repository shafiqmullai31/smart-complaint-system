# AI-Based Smart Complaint and Problem-Solving System

Students describe a problem, a local AI suggests fixes, and unresolved problems
become tickets that an admin assigns to staff and everyone tracks to closure.

| Folder | Contents |
|---|---|
| `app/` | Flutter app (student, staff and admin; Android and web) |
| `backend/` | FastAPI REST API, AI features, tests |
| `firebase/` | Firestore security rules |
| `docs/` | Architecture, API, testing and demo, project report |

## What you need (all free)
- Flutter 3.38 or newer, with Android Studio or Chrome
- Python 3.11 or 3.12
- [Ollama](https://ollama.com)
- Node.js (for the Firebase CLI) and a Google account

## 1. Firebase
1. In the [Firebase console](https://console.firebase.google.com) create a project (free Spark plan).
2. **Authentication → Sign-in method**: enable **Email/Password**.
3. **Firestore Database**: create a database in production mode.
4. Open the **Rules** tab, paste `firebase/firestore.rules`, and publish.
5. **Project settings → Service accounts → Generate new private key**.
   Save it as `backend/serviceAccountKey.json`. Never share or commit this file.

## 2. AI model
    ollama pull llama3.2:3b
About 2 GB. On a slow laptop use `llama3.2:1b` and set `OLLAMA_MODEL` in `.env`.

## 3. Backend
    cd backend
    python -m venv .venv
    .venv\Scripts\activate          # Windows
    source .venv/bin/activate       # macOS / Linux
    pip install -r requirements.txt -r requirements-dev.txt
    copy .env.example .env          # macOS / Linux: cp .env.example .env
    pytest
    python -m scripts.create_admin admin@college.edu "College Admin"
    uvicorn app.main:create_production_app --factory --env-file .env --host 0.0.0.0 --port 8000

The first start downloads the embedding model, so it needs internet.
Check `http://localhost:8000/health`; `"embeddings": true` means it loaded.
Interactive API documentation is at `http://localhost:8000/docs`.
Run a single server process (do not add `--workers`).

## 4. Flutter app
    cd app
    flutter create . --org edu.college --platforms=android,web
    flutter pub get
    npm install -g firebase-tools
    firebase login
    dart pub global activate flutterfire_cli
    flutterfire configure           # creates lib/firebase_options.dart

Then run one of these:

    flutter run -d chrome --web-port 5000                              # web
    flutter run                                                        # Android emulator
    flutter run --dart-define=API_URL=http://192.168.1.5:8000          # real phone

For a real phone use your computer's IP address, keep both on the same Wi-Fi,
and allow port 8000 in the firewall. Campus Wi-Fi often blocks this; a phone
hotspot works.

For an APK, first add `<uses-permission android:name="android.permission.INTERNET"/>`
inside `<manifest>` in `android/app/src/main/AndroidManifest.xml`, then run
`flutter build apk --dart-define=API_URL=http://YOUR-IP:8000`.

## 5. First use
1. Log in as the admin.
2. **Staff** tab → add a staff account and tick its categories.
3. Log out and register a student.

See `docs/TESTING_AND_DEMO.md` for the demonstration script.

## Troubleshooting
| Problem | Fix |
|---|---|
| "Cannot reach the server" | Backend not running, or wrong `API_URL` |
| Web app: request blocked | Run with `--web-port 5000`, or change `CORS_ORIGINS` |
| Chat answers are fixed bullet points | Ollama is not running or the model is not pulled |
| "Your session is invalid" | Service key and `flutterfire` project differ, or the PC clock is wrong |
| `material.dart is deprecated` notes | Informational on the newest Flutter; the app still uses it |

## Not included
- **Push notifications (FCM).** Notifications are in-app; the badge refreshes every 30 seconds.
- **Attachments/photos** on complaints (not in the requirements).
