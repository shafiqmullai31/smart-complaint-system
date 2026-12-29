"""API tests: real routes and rules, in-memory storage, fake login, no models."""
from datetime import datetime, timedelta, timezone

import httpx
import pytest
from fastapi.testclient import TestClient

from app.ai import AIService
from app.main import create_app
from app.service import ComplaintService
from app.store import MemoryStore


class FakeIdentity:
    def __init__(self):
        self.disabled = set()

    def verify(self, token):
        if token == "bad" or token in self.disabled:
            raise ValueError("bad token")
        return {"uid": token, "email": f"{token}@college.edu"}

    def create_user(self, email, password, name):
        return email.split("@")[0]

    def set_disabled(self, uid, disabled):
        (self.disabled.add if disabled else self.disabled.discard)(uid)


class Clock:
    now = datetime(2026, 1, 1, tzinfo=timezone.utc)

    def __call__(self):
        self.now += timedelta(seconds=1)
        return self.now


@pytest.fixture
def env():
    clock = Clock()
    service = ComplaintService(MemoryStore(), AIService(), clock=clock)
    client = TestClient(create_app(service, FakeIdentity()))

    def call(method, url, who=None, expect=None, **body):
        headers = {"Authorization": f"Bearer {who}"} if who else {}
        response = client.request(method, url, headers=headers, json=body or None)
        if expect is None:
            assert response.status_code < 300, response.text
        else:
            assert response.status_code == expect, response.text
        return response.json()

    service.store.set("users", "admin", {"userId": "admin", "name": "Admin", "role": "admin"})
    for uid in ("asha", "ravi"):
        call("POST", "/auth/register", uid, name=uid.title(), department="CSE", studentId="S1")
    call("POST", "/admin/staff", "admin", name="Kumar", email="kumar@college.edu",
         password="secret123", department="IT", assignedCategories=["Internet and Wi-Fi"])
    return call, service, clock


def new_complaint(call, who="asha", **extra):
    body = {"title": "Hostel Wi-Fi not working", "location": "Hostel", "block": "A",
            "description": "The wifi network is down for all students."} | extra
    return call("POST", "/complaints", who, **body)


def resolve(call, cid):
    call("POST", f"/complaints/{cid}/assign", "admin", staffId="kumar")
    call("POST", f"/complaints/{cid}/status", "kumar", status="In Progress")
    call("POST", f"/complaints/{cid}/status", "kumar", status="Resolved",
         comment="Restarted the access point")


def test_full_workflow(env):
    call, _, _ = env
    chat = call("POST", "/ai/chat", "asha", message="My hostel Wi-Fi is not working")
    assert chat["category"] == "Internet and Wi-Fi" and chat["suggestions"]
    follow = call("POST", "/ai/chat", "asha", sessionId=chat["sessionId"],
                  message="Other students also have the same issue")
    assert "Register Complaint" in follow["reply"]

    c = new_complaint(call, sessionId=chat["sessionId"])
    assert c["ticketNumber"] == "CMP1001" and c["status"] == "Submitted"
    assert c["category"] == "Internet and Wi-Fi" and c["priority"] == "Medium"
    assert c["aiSuggestedSolution"]
    assert new_complaint(call)["ticketNumber"] == "CMP1002"

    cid = c["complaintId"]
    call("POST", f"/complaints/{cid}/status", "admin", status="Under Review")
    resolve(call, cid)
    assert call("POST", f"/complaints/{cid}/confirm", "asha", resolved=True)["status"] == "Closed"
    call("POST", f"/complaints/{cid}/feedback", "asha", rating=5, isResolved=True)
    call("POST", f"/complaints/{cid}/feedback", "asha", 409, rating=4, isResolved=True)

    detail = call("GET", f"/complaints/{cid}", "asha")
    assert [h["newStatus"] for h in detail["history"]] == [
        "Submitted", "Under Review", "Assigned", "In Progress", "Resolved", "Closed"]
    titles = [n["title"] for n in call("GET", "/notifications", "asha")]
    assert {"Complaint submitted", "Complaint assigned", "Complaint resolved"} <= set(titles)
    stats = call("GET", "/admin/analytics", "admin")
    assert stats["total"] == 2 and stats["resolved"] == 1 and stats["averageRating"] == 5


def test_reopen_then_resolve_again_allows_new_feedback(env):
    call, _, _ = env
    cid = new_complaint(call)["complaintId"]
    resolve(call, cid)
    call("POST", f"/complaints/{cid}/feedback", "asha", rating=1, isResolved=False)
    assert call("GET", f"/complaints/{cid}", "asha")["status"] == "Reopened"
    call("POST", f"/complaints/{cid}/status", "kumar", status="In Progress")
    call("POST", f"/complaints/{cid}/status", "kumar", status="Resolved", comment="Replaced it")
    call("POST", f"/complaints/{cid}/feedback", "asha", rating=4, isResolved=True)
    assert call("GET", f"/complaints/{cid}", "asha")["status"] == "Closed"


def test_access_control(env):
    call, _, _ = env
    cid = new_complaint(call)["complaintId"]
    call("GET", "/complaints", expect=401)
    call("GET", "/complaints", "bad", expect=401)
    call("GET", f"/complaints/{cid}", "ravi", expect=404)
    call("GET", f"/complaints/{cid}", "kumar", expect=404)  # not assigned yet
    assert call("GET", "/complaints", "ravi") == []
    call("GET", "/admin/users", "asha", expect=403)
    call("POST", f"/complaints/{cid}/assign", "asha", 403, staffId="kumar")
    call("POST", f"/complaints/{cid}/status", "asha", 403, status="Resolved")
    call("POST", "/auth/register", "eve", 422, name="Eve", department="CSE",
         studentId="S9", role="admin")
    note = call("GET", "/notifications", "asha")[0]
    call("POST", f"/notifications/{note['notificationId']}/read", "ravi", expect=404)


def test_invalid_moves(env):
    call, _, _ = env
    cid = new_complaint(call)["complaintId"]
    call("POST", f"/complaints/{cid}/confirm", "asha", 409, resolved=True)
    call("POST", f"/complaints/{cid}/feedback", "asha", 409, rating=3, isResolved=True)
    call("POST", f"/complaints/{cid}/assign", "admin", staffId="kumar")
    call("POST", f"/complaints/{cid}/status", "kumar", 409, status="Resolved", comment="skipped")
    call("POST", f"/complaints/{cid}/status", "kumar", status="In Progress")
    call("POST", f"/complaints/{cid}/status", "kumar", 400, status="Resolved")


def test_disabled_staff_is_locked_out_and_not_assignable(env):
    call, _, _ = env
    cid = new_complaint(call)["complaintId"]
    call("PATCH", "/admin/staff/kumar", "admin", active=False)
    call("GET", "/complaints", "kumar", expect=401)
    call("POST", f"/complaints/{cid}/assign", "admin", 400, staffId="kumar")


def test_overdue_escalation_and_triage(env):
    call, _, clock = env
    cid = new_complaint(call)["complaintId"]
    call("POST", f"/complaints/{cid}/escalate", "admin", expect=409)
    clock.now += timedelta(days=4)
    assert call("POST", f"/complaints/{cid}/escalate", "admin")["priority"] == "High"
    out = call("PATCH", f"/complaints/{cid}/triage", "admin", category="Hostel", priority="Low")
    assert out["category"] == "Hostel" and out["aiCategory"] == "Internet and Wi-Fi"
    call("PATCH", f"/complaints/{cid}/triage", "admin", 400, category="Nope")


def test_hazard_is_escalated_and_cannot_be_downgraded(env):
    call, _, _ = env
    chat = call("POST", "/ai/chat", "asha", message="Sparks and smoke from the switch board")
    assert chat["escalate"] and chat["suggestions"] == []
    c = new_complaint(call, description="Sparks coming from the socket in my room",
                      priority="Low")
    assert c["priority"] == "High"


def test_similar_hides_other_students(env):
    call, _, _ = env
    cid = new_complaint(call)["complaintId"]
    resolve(call, cid)
    found = call("POST", "/ai/similar", "ravi", text="wifi network down in hostel")
    assert found[0]["resolution"] == "Restarted the access point"
    assert not {"studentId", "studentName", "location", "complaintId"} & set(found[0])


def test_categories(env):
    call, _, _ = env
    call("PUT", "/admin/categories", "admin", name="Canteen", active=True)
    call("PUT", "/admin/categories", "admin", name="Library", active=False)
    names = [c["name"] for c in call("GET", "/categories", "asha")]
    assert "Canteen" in names and "Library" not in names


@pytest.mark.parametrize("handler,source", [
    (lambda r: httpx.Response(200, json={"message": {"content": "Reconnect. Solved?"}}), "ollama"),
    (lambda r: httpx.Response(200, json={"message": {"content": "Open the fuse box"}}), "knowledge-base"),
    (lambda r: httpx.Response(500), "knowledge-base"),
    (lambda r: httpx.Response(200, json={"unexpected": 1}), "knowledge-base"),
])
def test_ollama_output_and_fallback(handler, source):
    ai = AIService(ollama_url="http://ollama",
                   client=httpx.Client(transport=httpx.MockTransport(handler)))
    assert ai.reply([{"role": "user", "content": "wifi is slow"}])["source"] == source


def test_embedding_path():
    def fake(texts):
        return [[float("wifi" in t.lower()), float("bus" in t.lower()), 0.01] for t in texts]

    ai = AIService(embedder=fake)
    assert ai.classify("the bus is late")["category"] == "Transport"
    rows = [{"title": "wifi down", "description": "x"}, {"title": "bus late", "description": "y"}]
    assert ai.similar("wifi problem", rows)[0][1]["title"] == "wifi down"
