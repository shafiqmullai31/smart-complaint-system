"""REST API. Run with: uvicorn app.main:create_production_app --factory"""
import os

from fastapi import Depends, FastAPI, HTTPException, Request
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse

from . import models as m
from .ai import AIService, load_embedder
from .auth import FirebaseIdentity, current_user, require, token_claims
from .service import ComplaintService, ServiceError
from .store import FirestoreStore

student, staff_or_admin, admin = require("student"), require("staff", "admin"), require("admin")


def create_app(service: ComplaintService, identity) -> FastAPI:
    app = FastAPI(title="Smart Complaint System API", version="1.0")
    app.state.service, app.state.identity = service, identity
    store, ai = service.store, service.ai
    origins = [o.strip() for o in os.getenv("CORS_ORIGINS", "http://localhost:5000").split(",") if o.strip()]
    local_dev = any("localhost" in o or "127.0.0.1" in o for o in origins)
    app.add_middleware(
        CORSMiddleware,
        allow_origins=origins,
        allow_origin_regex=r"^http://(localhost|127\.0\.0\.1)(:\d+)?$" if local_dev else None,
        allow_methods=["*"],
        allow_headers=["*"],
    )

    @app.exception_handler(ServiceError)
    def service_error(_: Request, error: ServiceError):
        return JSONResponse({"detail": str(error)}, status_code=error.status)

    @app.get("/health")
    def health():
        return {"status": "ok", "embeddings": ai.embedder is not None, "model": ai.model}

    # ---- profile ----------------------------------------------------------
    @app.post("/auth/register", status_code=201)
    def register(body: m.RegisterIn, claims: dict = Depends(token_claims)):
        uid = claims["uid"]
        if store.get("users", uid):
            raise HTTPException(409, "Profile already exists")
        # The role is fixed by the server; a client can never choose it.
        user = {"userId": uid, "email": claims.get("email", ""), "role": "student",
                **body.model_dump(), "createdAt": service.now()}
        store.set("users", uid, user)
        return user

    @app.get("/me")
    def me(user: dict = Depends(current_user)):
        return user

    # ---- AI ---------------------------------------------------------------
    @app.post("/ai/chat")
    def chat(body: m.ChatIn, user: dict = Depends(student)):
        if body.sessionId:
            session = store.get("chat_sessions", body.sessionId)
            if not session or session["userId"] != user["userId"]:
                raise HTTPException(404, "Chat session not found")
        else:
            session = {"sessionId": store.new_id(), "userId": user["userId"],
                       "messages": [], "problemDescription": body.message,
                       "suggestedSolutions": [], "isResolved": None,
                       "createdAt": service.now()}
        session["messages"].append({"role": "user", "content": body.message})
        session["messages"] = session["messages"][-30:]
        answer = ai.reply(session["messages"])
        session["messages"].append({"role": "assistant", "content": answer["reply"]})
        session["suggestedSolutions"] = answer["suggestions"]
        store.set("chat_sessions", session["sessionId"], session)
        return {**answer, "sessionId": session["sessionId"]}

    @app.post("/ai/chat/{session_id}/result")
    def chat_result(session_id: str, body: m.ChatFeedbackIn, user: dict = Depends(student)):
        session = store.get("chat_sessions", session_id)
        if not session or session["userId"] != user["userId"]:
            raise HTTPException(404, "Chat session not found")
        store.update("chat_sessions", session_id, {"isResolved": body.resolved})
        return {"ok": True}

    @app.post("/ai/classify")
    def classify(body: m.TextIn, _: dict = Depends(current_user)):
        result = ai.classify(body.text)
        if result["category"] not in {c["name"] for c in service.categories()}:
            result["category"] = "Other"
        return result

    @app.post("/ai/similar")
    def similar(body: m.TextIn, user: dict = Depends(current_user)):
        return service.similar(user, body.text)

    # ---- complaints -------------------------------------------------------
    @app.get("/categories")
    def categories(user: dict = Depends(current_user)):
        return service.categories(include_inactive=user["role"] == "admin")

    @app.post("/complaints", status_code=201)
    def create_complaint(body: m.ComplaintIn, user: dict = Depends(student)):
        return service.create(user, body.model_dump())

    @app.get("/complaints")
    def list_complaints(user: dict = Depends(current_user)):
        return service.list_for(user)

    @app.get("/complaints/{cid}")
    def complaint(cid: str, user: dict = Depends(current_user)):
        return service.detail(user, cid)

    @app.patch("/complaints/{cid}/triage")
    def triage(cid: str, body: m.TriageIn, user: dict = Depends(admin)):
        return service.triage(user, cid, body.category, body.priority)

    @app.post("/complaints/{cid}/assign")
    def assign(cid: str, body: m.AssignIn, user: dict = Depends(admin)):
        return service.assign(user, cid, body.staffId, body.comment)

    @app.post("/complaints/{cid}/status")
    def status(cid: str, body: m.StatusIn, user: dict = Depends(staff_or_admin)):
        return service.set_status(user, cid, body.status, body.comment)

    @app.post("/complaints/{cid}/comments")
    def comments(cid: str, body: m.CommentIn, user: dict = Depends(staff_or_admin)):
        return service.comment(user, cid, body.comment)

    @app.post("/complaints/{cid}/confirm")
    def confirm(cid: str, body: m.ConfirmIn, user: dict = Depends(student)):
        return service.confirm(user, cid, body.resolved, body.comment)

    @app.post("/complaints/{cid}/feedback", status_code=201)
    def feedback(cid: str, body: m.FeedbackIn, user: dict = Depends(student)):
        return service.feedback(user, cid, body.rating, body.comment, body.isResolved)

    @app.post("/complaints/{cid}/escalate")
    def escalate(cid: str, user: dict = Depends(admin)):
        return service.escalate(user, cid)

    # ---- notifications ----------------------------------------------------
    @app.get("/notifications")
    def notifications(user: dict = Depends(current_user)):
        rows = store.query("notifications", userId=user["userId"])
        return sorted(rows, key=lambda n: n["createdAt"], reverse=True)[:100]

    @app.post("/notifications/{nid}/read")
    def read_notification(nid: str, user: dict = Depends(current_user)):
        row = store.get("notifications", nid)
        if not row or row["userId"] != user["userId"]:
            raise HTTPException(404, "Notification not found")
        store.update("notifications", nid, {"isRead": True})
        return {"ok": True}

    # ---- administration ---------------------------------------------------
    @app.get("/admin/users")
    def users(_: dict = Depends(admin)):
        return sorted(store.query("users"), key=lambda u: u["name"].lower())

    @app.get("/admin/staff")
    def list_staff(_: dict = Depends(admin)):
        return sorted(store.query("staff"), key=lambda s: s["name"].lower())

    def check_categories(names):
        unknown = set(names) - {c["name"] for c in service.categories()}
        if unknown:
            raise HTTPException(400, f"Unknown categories: {', '.join(sorted(unknown))}")

    @app.post("/admin/staff", status_code=201)
    def create_staff(body: m.StaffIn, _: dict = Depends(admin)):
        check_categories(body.assignedCategories)
        try:
            uid = identity.create_user(body.email, body.password, body.name)
        except Exception as error:
            raise HTTPException(400, f"Could not create account: {error}")
        record = {"staffId": uid, "name": body.name, "email": body.email,
                  "department": body.department,
                  "assignedCategories": body.assignedCategories, "active": True}
        store.set("staff", uid, record)
        store.set("users", uid, {"userId": uid, "name": body.name, "email": body.email,
                                 "role": "staff", "department": body.department,
                                 "createdAt": service.now()})
        return record

    @app.patch("/admin/staff/{uid}")
    def update_staff(uid: str, body: m.StaffUpdateIn, _: dict = Depends(admin)):
        if not store.get("staff", uid):
            raise HTTPException(404, "Staff member not found")
        changes = body.model_dump(exclude_none=True)
        check_categories(changes.get("assignedCategories", []))
        if "active" in changes:
            identity.set_disabled(uid, not changes["active"])
        if changes:
            store.update("staff", uid, changes)
        if "department" in changes:
            store.update("users", uid, {"department": changes["department"]})
        return store.get("staff", uid)

    @app.put("/admin/categories")
    def save_category(body: m.CategoryIn, _: dict = Depends(admin)):
        if "/" in body.name:
            raise HTTPException(400, "Category names cannot contain '/'")
        if body.name == "Other" and not body.active:
            raise HTTPException(400, "'Other' cannot be disabled")
        store.set("categories", body.name, body.model_dump())
        return body

    @app.get("/admin/analytics")
    def analytics(_: dict = Depends(admin)):
        return service.analytics()

    return app


def init_firebase():
    import firebase_admin

    if not firebase_admin._apps:
        firebase_admin.initialize_app()  # reads GOOGLE_APPLICATION_CREDENTIALS


def create_production_app() -> FastAPI:
    init_firebase()
    ai = AIService(
        embedder=load_embedder(),
        ollama_url=os.getenv("OLLAMA_URL", "http://127.0.0.1:11434"),
        model=os.getenv("OLLAMA_MODEL", "llama3.2:3b"),
    )
    return create_app(ComplaintService(FirestoreStore(), ai), FirebaseIdentity())
