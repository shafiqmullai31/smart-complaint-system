"""Business rules: who may do what, and which status changes are allowed."""
import functools
import threading
from datetime import datetime, timedelta, timezone

from .models import CATEGORIES

OVERDUE_HOURS = {"High": 24, "Medium": 72, "Low": 168}
OPEN_STATUSES = {"Submitted", "Under Review", "Assigned", "In Progress", "Reopened"}
ASSIGNABLE = {"Submitted", "Under Review", "Assigned", "In Progress", "Reopened"}
STAFF_MOVES = {
    "Assigned": {"In Progress"},
    "Reopened": {"In Progress"},
    "In Progress": {"Resolved"},
}


class ServiceError(Exception):
    def __init__(self, message: str, status: int = 400):
        super().__init__(message)
        self.status = status


def locked(method):
    """One change at a time, so two requests cannot both move the same ticket."""
    @functools.wraps(method)
    def wrapper(self, *args, **kwargs):
        with self._lock:
            return method(self, *args, **kwargs)
    return wrapper


class ComplaintService:
    def __init__(self, store, ai, clock=None):
        self.store = store
        self.ai = ai
        self.clock = clock or (lambda: datetime.now(timezone.utc))
        self._lock = threading.RLock()

    def now(self) -> str:
        return self.clock().isoformat()

    # ---- helpers ---------------------------------------------------------
    def notify(self, user_id, title, message, complaint_id):
        nid = self.store.new_id()
        self.store.set("notifications", nid, {
            "notificationId": nid, "userId": user_id, "title": title,
            "message": message, "complaintId": complaint_id,
            "isRead": False, "createdAt": self.now(),
        })

    def _history(self, complaint, old, new, user, comment=""):
        hid = self.store.new_id()
        self.store.set("complaint_history", hid, {
            "historyId": hid, "complaintId": complaint["complaintId"],
            "oldStatus": old, "newStatus": new, "updatedBy": user["userId"],
            "updatedByName": user["name"], "comment": comment, "timestamp": self.now(),
        })

    def _save(self, complaint, **changes):
        changes["updatedAt"] = self.now()
        complaint.update(changes)
        self.store.update("complaints", complaint["complaintId"], changes)

    def _move(self, complaint, new, user, comment="", **changes):
        old = complaint["status"]
        self._save(complaint, status=new, **changes)
        self._history(complaint, old, new, user, comment)

    def decorate(self, complaint: dict) -> dict:
        age = self.clock() - datetime.fromisoformat(complaint["openedAt"])
        limit = timedelta(hours=OVERDUE_HOURS[complaint["priority"]])
        return {**complaint,
                "overdue": complaint["status"] in OPEN_STATUSES and age > limit}

    def categories(self, include_inactive=False) -> list[dict]:
        saved = {c["name"]: c for c in self.store.query("categories")}
        merged = {name: {"name": name, "active": True} for name in CATEGORIES}
        merged.update(saved)
        return [c for c in merged.values() if include_inactive or c["active"]]

    def _check_category(self, name):
        if name not in {c["name"] for c in self.categories()}:
            raise ServiceError("Unknown or inactive category")

    def get_for(self, user, complaint_id) -> dict:
        complaint = self.store.get("complaints", complaint_id)
        allowed = complaint and (
            user["role"] == "admin"
            or (user["role"] == "student" and complaint["studentId"] == user["userId"])
            or (user["role"] == "staff" and complaint["assignedStaffId"] == user["userId"])
        )
        if not allowed:  # same answer for "missing" and "not yours"
            raise ServiceError("Complaint not found", 404)
        return complaint

    def list_for(self, user) -> list[dict]:
        filters = {
            "student": {"studentId": user["userId"]},
            "staff": {"assignedStaffId": user["userId"]},
            "admin": {},
        }[user["role"]]
        rows = self.store.query("complaints", **filters)
        rows.sort(key=lambda c: c["createdAt"], reverse=True)
        return [self.decorate(c) for c in rows]

    def detail(self, user, complaint_id) -> dict:
        complaint = self.decorate(self.get_for(user, complaint_id))
        history = self.store.query("complaint_history", complaintId=complaint_id)
        history.sort(key=lambda h: h["timestamp"])
        feedback = self.store.query("feedback", complaintId=complaint_id)
        return {**complaint, "history": history, "feedback": feedback}

    # ---- actions ---------------------------------------------------------
    @locked
    def create(self, student, data: dict) -> dict:
        text = f"{data['title']}. {data['description']}"
        guess = self.ai.classify(text)
        category = data.get("category") or guess["category"]
        self._check_category(category)
        session = None
        if data.get("sessionId"):
            session = self.store.get("chat_sessions", data["sessionId"])
            if not session or session["userId"] != student["userId"]:
                raise ServiceError("Chat session not found", 404)
        priority = data.get("priority") or guess["priority"]
        if guess["priority"] == "High":  # a student cannot downgrade a hazard
            priority = "High"
        cid, now = self.store.new_id(), self.now()
        complaint = {
            "complaintId": cid,
            "ticketNumber": f"CMP{self.store.next_ticket_number()}",
            "studentId": student["userId"], "studentName": student["name"],
            "title": data["title"], "description": data["description"],
            "location": data["location"], "block": data["block"],
            "category": category, "priority": priority,
            "aiCategory": guess["category"], "aiPriority": guess["priority"],
            "status": "Submitted", "assignedStaffId": None, "assignedStaffName": None,
            "aiSuggestedSolution": session["suggestedSolutions"] if session else [],
            "resolutionNotes": "", "escalated": False,
            "createdAt": now, "openedAt": now, "updatedAt": now, "resolvedAt": None,
        }
        self.store.set("complaints", cid, complaint)
        self._history(complaint, None, "Submitted", student)
        self.notify(student["userId"], "Complaint submitted",
                    f"{complaint['ticketNumber']} was registered.", cid)
        return self.decorate(complaint)

    @locked
    def triage(self, admin, complaint_id, category=None, priority=None) -> dict:
        complaint = self.get_for(admin, complaint_id)
        changes = {}
        if category:
            self._check_category(category)
            changes["category"] = category
        if priority:
            changes["priority"] = priority
        if changes:
            self._save(complaint, **changes)
            note = ", ".join(f"{k} set to {v}" for k, v in changes.items())
            self._history(complaint, complaint["status"], complaint["status"], admin, note)
        return self.decorate(complaint)

    @locked
    def assign(self, admin, complaint_id, staff_id, comment="") -> dict:
        complaint = self.get_for(admin, complaint_id)
        if complaint["status"] not in ASSIGNABLE:
            raise ServiceError(f"A {complaint['status']} complaint cannot be assigned", 409)
        staff = self.store.get("staff", staff_id)
        if not staff or not staff["active"]:
            raise ServiceError("Choose an active staff member")
        self._move(complaint, "Assigned", admin, comment or f"Assigned to {staff['name']}",
                   assignedStaffId=staff_id, assignedStaffName=staff["name"])
        self.notify(complaint["studentId"], "Complaint assigned",
                    f"{complaint['ticketNumber']} was assigned to {staff['name']}.", complaint_id)
        self.notify(staff_id, "New assignment",
                    f"{complaint['ticketNumber']}: {complaint['title']}", complaint_id)
        return self.decorate(complaint)

    @locked
    def set_status(self, user, complaint_id, status, comment="") -> dict:
        complaint = self.get_for(user, complaint_id)
        current = complaint["status"]
        if user["role"] == "admin":
            allowed = current == "Submitted" and status == "Under Review"
        else:
            allowed = user["role"] == "staff" and status in STAFF_MOVES.get(current, set())
        if not allowed:
            raise ServiceError(f"Cannot change {current} to {status}", 409)
        changes = {}
        if status == "Resolved":
            if len(comment) < 5:
                raise ServiceError("Enter resolution details (at least 5 characters)")
            changes = {"resolutionNotes": comment, "resolvedAt": self.now()}
        self._move(complaint, status, user, comment, **changes)
        title = "Complaint resolved" if status == "Resolved" else "Status updated"
        message = f"{complaint['ticketNumber']} is now {status}."
        if comment:
            message += f" Note: {comment}"
        self.notify(complaint["studentId"], title, message, complaint_id)
        return self.decorate(complaint)

    @locked
    def comment(self, user, complaint_id, text) -> dict:
        complaint = self.get_for(user, complaint_id)
        if user["role"] == "student":
            raise ServiceError("Only staff can add progress comments", 403)
        self._save(complaint)
        self._history(complaint, complaint["status"], complaint["status"], user, text)
        self.notify(complaint["studentId"], "New update",
                    f"{complaint['ticketNumber']}: {text}", complaint_id)
        return self.decorate(complaint)

    def _reopen(self, student, complaint, comment):
        now = self.now()
        self._move(complaint, "Reopened", student, comment,
                   openedAt=now, resolvedAt=None, escalated=False)
        targets = [u["userId"] for u in self.store.query("users", role="admin")]
        if complaint["assignedStaffId"]:
            targets.append(complaint["assignedStaffId"])
        for user_id in targets:
            self.notify(user_id, "Complaint reopened",
                        f"{complaint['ticketNumber']} was reopened.", complaint["complaintId"])

    @locked
    def confirm(self, student, complaint_id, resolved, comment="") -> dict:
        """Student answers 'is it fixed?' or reopens a closed complaint."""
        complaint = self.get_for(student, complaint_id)
        status = complaint["status"]
        if resolved and status == "Resolved":
            self._move(complaint, "Closed", student, comment or "Confirmed by student")
        elif not resolved and status in {"Resolved", "Closed"}:
            self._reopen(student, complaint, comment or "Issue still unresolved")
        else:
            raise ServiceError(f"Not possible while the complaint is {status}", 409)
        return self.decorate(complaint)

    @locked
    def feedback(self, student, complaint_id, rating, comment, is_resolved) -> dict:
        complaint = self.get_for(student, complaint_id)
        if complaint["status"] not in {"Resolved", "Closed"}:
            raise ServiceError("Feedback is allowed after resolution", 409)
        # One feedback per resolution round.
        fid = f"{complaint_id}_{complaint['openedAt']}".replace(":", "-").replace("+", "-")
        if self.store.get("feedback", fid):
            raise ServiceError("Feedback already submitted", 409)
        record = {
            "feedbackId": fid, "complaintId": complaint_id,
            "studentId": student["userId"], "staffId": complaint["assignedStaffId"],
            "rating": rating, "comment": comment, "isResolved": is_resolved,
            "createdAt": self.now(),
        }
        self.store.set("feedback", fid, record)
        if not is_resolved:
            self._reopen(student, complaint, comment or "Marked unresolved in feedback")
        elif complaint["status"] == "Resolved":
            self._move(complaint, "Closed", student, "Confirmed in feedback")
        return record

    @locked
    def escalate(self, admin, complaint_id) -> dict:
        complaint = self.get_for(admin, complaint_id)
        if not self.decorate(complaint)["overdue"]:
            raise ServiceError("Only overdue complaints can be escalated", 409)
        if complaint["escalated"]:
            raise ServiceError("Already escalated", 409)
        self._save(complaint, escalated=True, priority="High")
        self._history(complaint, complaint["status"], complaint["status"], admin,
                      "Escalated as overdue")
        for user_id in filter(None, [complaint["assignedStaffId"], complaint["studentId"]]):
            self.notify(user_id, "Complaint escalated",
                        f"{complaint['ticketNumber']} was escalated.", complaint_id)
        return self.decorate(complaint)

    # ---- AI helpers that need stored data --------------------------------
    def similar(self, user, text: str) -> list[dict]:
        matches = self.ai.similar(text, self.store.query("complaints"))
        # No names, ids or locations: other students stay anonymous.
        return [{
            "description": c["title"], "category": c["category"],
            "status": c["status"], "resolution": c["resolutionNotes"],
            "score": round(score, 2),
        } for score, c in matches]

    # ---- reports ---------------------------------------------------------
    def analytics(self) -> dict:
        rows = [self.decorate(c) for c in self.store.query("complaints")]
        feedback = self.store.query("feedback")

        def count(key):
            result: dict[str, int] = {}
            for row in rows:
                result[row[key]] = result.get(row[key], 0) + 1
            return dict(sorted(result.items(), key=lambda kv: -kv[1]))

        hours = [
            (datetime.fromisoformat(c["resolvedAt"])
             - datetime.fromisoformat(c["createdAt"])).total_seconds() / 3600
            for c in rows if c["resolvedAt"]
        ]
        workload: dict[str, int] = {}
        for c in rows:
            if c["assignedStaffName"] and c["status"] in OPEN_STATUSES:
                name = c["assignedStaffName"]
                workload[name] = workload.get(name, 0) + 1
        by_status = count("status")
        ratings = [f["rating"] for f in feedback]
        return {
            "total": len(rows),
            "new": by_status.get("Submitted", 0),
            "pending": sum(1 for c in rows if c["status"] in OPEN_STATUSES),
            "assigned": by_status.get("Assigned", 0),
            "inProgress": by_status.get("In Progress", 0),
            "resolved": by_status.get("Resolved", 0) + by_status.get("Closed", 0),
            "reopened": by_status.get("Reopened", 0),
            "overdue": sum(1 for c in rows if c["overdue"]),
            "byStatus": by_status,
            "byCategory": count("category"),
            "staffWorkload": workload,
            "averageResolutionHours": round(sum(hours) / len(hours), 1) if hours else None,
            "averageRating": round(sum(ratings) / len(ratings), 1) if ratings else None,
            "ratingCount": len(ratings),
        }
