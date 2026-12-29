# Architecture

    Flutter app (Android / Web)
        |  Firebase Auth: sign in, get ID token
        |  HTTPS/HTTP + token
    FastAPI backend ---- Ollama (local language model)
        |          \---- Sentence Transformers (local embeddings)
    Cloud Firestore (only the backend can access it)

## Layers (backend)
| File | Responsibility |
|---|---|
| `main.py` | REST routes |
| `auth.py` | Token check and roles |
| `service.py` | Business rules and status changes |
| `ai.py`, `knowledge.py` | Classification, chat, similarity, safety filter |
| `store.py` | Firestore, or in memory for tests |
| `models.py` | Input validation |

## App
`main.dart` (theme, start-up), `session.dart` (login state), `api.dart` (REST),
`widgets.dart` (shared UI), `screens/` (auth, home, student, detail, staff, admin).

## Screen flow
    Splash -> Login <-> Student registration
    Student: Home | Assistant -> Solution -> Complaint form | My complaints -> Details -> Feedback
    Staff:   Dashboard | Assigned complaints -> Staff details
    Admin:   Dashboard -> Users, Categories | All complaints -> Details -> Assign staff
             | Staff management | Reports
    All:     Notifications, Profile

Student, staff and admin complaint details share one screen whose buttons
change with the role.

## Status rules
| From | To | Who |
|---|---|---|
| Submitted | Under Review | Admin |
| Submitted, Under Review, Assigned, In Progress, Reopened | Assigned | Admin |
| Assigned, Reopened | In Progress | Assigned staff |
| In Progress | Resolved (note required) | Assigned staff |
| Resolved | Closed | Student |
| Resolved, Closed | Reopened | Student |

Overdue: High after 24 h, Medium after 72 h, Low after 168 h. The admin can then escalate.

## Firestore collections
| Collection (document id) | Fields |
|---|---|
| `users` (uid) | userId, name, email, role, department, studentId, createdAt |
| `staff` (uid) | staffId, name, email, department, assignedCategories, active |
| `complaints` (id) | complaintId, ticketNumber, studentId, studentName, title, description, category, priority, aiCategory, aiPriority, location, block, status, assignedStaffId, assignedStaffName, aiSuggestedSolution, resolutionNotes, escalated, createdAt, openedAt, updatedAt, resolvedAt |
| `complaint_history` (id) | historyId, complaintId, oldStatus, newStatus, updatedBy, updatedByName, comment, timestamp |
| `chat_sessions` (id) | sessionId, userId, messages, problemDescription, suggestedSolutions, isResolved, createdAt |
| `notifications` (id) | notificationId, userId, title, message, complaintId, isRead, createdAt |
| `feedback` (complaint + round) | feedbackId, complaintId, studentId, staffId, rating, comment, isResolved, createdAt |
| `categories` (name) | name, active |
| `counters/tickets` | last |

Ticket numbers start at CMP1001 and are issued in a Firestore transaction.

## AI design
- **Category:** cosine similarity between the text and example phrases for each
  category (`all-MiniLM-L6-v2`); keyword matching if the model is missing.
  Admin-added categories can be chosen by hand but are not predicted.
- **Priority:** simple keyword rules, so every decision can be explained.
- **Chat:** Ollama with a restricted system prompt; built-in tips if unavailable.
- **Safety:** hazard words skip the model, give an emergency message and force High priority.
- **Similar complaints:** embeddings, showing only title, category, status and resolution.

## Security
Firebase Authentication; role stored on the server; ownership checked on every
request; Firestore closed to clients; passwords handled only by Firebase; the
service key stays on the backend. Local demo traffic is plain HTTP, so use
HTTPS if you ever host it.

## Known limits
- One server process (status changes are locked in memory).
- Lists are not paginated; suitable for a college-project data size.
- The hazard filter is a word list and can miss or over-flag cases.
- Complaint titles shown as "similar" may contain whatever a student typed.
