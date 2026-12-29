# Testing

## Automated
    cd backend && pytest          # workflow, permissions, status rules, AI fallbacks
    cd app && flutter analyze && flutter test

The backend tests use in-memory storage, a fake login and no AI models, so test
the real Firebase and Ollama setup with the checklist below.

## Manual checklist (fill in the result column)
| # | Test | Expected | Result |
|---|---|---|---|
| 1 | Register a student, log out, log in | Student home opens | |
| 2 | Wrong password | Error message | |
| 3 | Ask "My hostel Wi-Fi is not working" | Steps and a question | |
| 4 | Ask "Sparks from the switch board" | Emergency message, no steps | |
| 5 | Register a complaint from the chat | CMP number shown | |
| 6 | Submit an empty form | Validation messages | |
| 7 | Admin assigns to staff | Status Assigned, both notified | |
| 8 | Staff starts, comments, resolves | Timeline updates with times | |
| 9 | Student confirms and rates | Status Closed | |
| 10 | Student reopens | Status Reopened, staff notified | |
| 11 | Log in as a second student | First student's tickets not visible | |
| 12 | Disable the staff account | Staff cannot use the app | |
| 13 | Reports tab | Charts match the data | |
| 14 | Stop Ollama, then chat | Built-in tips appear | |

# Demonstration script (about 8 minutes)
Before: start Ollama and the backend, create one admin and one IT staff member,
send one chat message to warm up the model, and resolve one earlier Wi-Fi
complaint so "Similar complaints" has something to show.

Tip: use three windows (Android emulator for the student, Chrome for the admin,
a Chrome incognito window for staff).

1. Student: "My hostel Wi-Fi is not working." Show the AI suggestions.
2. "Other students also have the same issue." Open **View solution**.
3. Point out the similar complaint and its resolution. Tap **Register Complaint**.
4. Admin: show the AI category and priority, then assign the IT staff member.
5. Staff: Start work, add a comment, Mark resolved.
6. Student: open notifications, confirm the fix, give 5 stars.
7. Admin: show the Reports tab.
8. Show a safety message: "There is smoke coming from the fan."
