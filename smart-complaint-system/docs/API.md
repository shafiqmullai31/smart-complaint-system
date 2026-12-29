# REST API
All routes except `/health` need `Authorization: Bearer <Firebase ID token>`.
Try them at `http://localhost:8000/docs`. Errors return `{"detail": "..."}`.

| Method and path | Role | Body |
|---|---|---|
| GET /health | public | |
| POST /auth/register | new account | name, department, studentId |
| GET /me | any | |
| POST /ai/chat | student | message, sessionId? |
| POST /ai/chat/{sessionId}/result | student | resolved |
| POST /ai/classify | any | text |
| POST /ai/similar | any | text |
| GET /categories | any | |
| POST /complaints | student | title, description, location, block, category?, priority?, sessionId? |
| GET /complaints | any | (students see own, staff assigned, admin all) |
| GET /complaints/{id} | owner, assignee, admin | |
| PATCH /complaints/{id}/triage | admin | category?, priority? |
| POST /complaints/{id}/assign | admin | staffId, comment? |
| POST /complaints/{id}/status | staff, admin | status, comment? |
| POST /complaints/{id}/comments | staff, admin | comment |
| POST /complaints/{id}/confirm | student | resolved, comment? |
| POST /complaints/{id}/feedback | student | rating (1-5), comment?, isResolved |
| POST /complaints/{id}/escalate | admin | |
| GET /notifications | any | |
| POST /notifications/{id}/read | owner | |
| GET /admin/users | admin | |
| GET, POST /admin/staff | admin | name, email, password, department, assignedCategories |
| PATCH /admin/staff/{id} | admin | department?, assignedCategories?, active? |
| PUT /admin/categories | admin | name, active |
| GET /admin/analytics | admin | |
