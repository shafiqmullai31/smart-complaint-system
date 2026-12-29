"""Request bodies and fixed values."""
from typing import Literal

from pydantic import BaseModel, ConfigDict, Field

CATEGORIES = [
    "Hostel", "Classroom", "Laboratory", "Internet and Wi-Fi", "Electrical",
    "Plumbing", "Sanitation", "Transport", "Library", "Other",
]
PRIORITIES = ["Low", "Medium", "High"]
STATUSES = [
    "Submitted", "Under Review", "Assigned", "In Progress",
    "Resolved", "Closed", "Reopened",
]
Priority = Literal["Low", "Medium", "High"]


class Body(BaseModel):
    model_config = ConfigDict(str_strip_whitespace=True, extra="forbid")


class RegisterIn(Body):
    name: str = Field(min_length=2, max_length=80)
    department: str = Field(min_length=2, max_length=80)
    studentId: str = Field(min_length=2, max_length=40)


class ChatIn(Body):
    message: str = Field(min_length=2, max_length=1000)
    sessionId: str | None = None


class ChatFeedbackIn(Body):
    resolved: bool


class TextIn(Body):
    text: str = Field(min_length=5, max_length=2000)


class ComplaintIn(Body):
    title: str = Field(min_length=5, max_length=120)
    description: str = Field(min_length=10, max_length=2000)
    location: str = Field(min_length=2, max_length=120)
    block: str = Field(min_length=1, max_length=80)
    category: str | None = None
    priority: Priority | None = None
    sessionId: str | None = None


class TriageIn(Body):
    category: str | None = None
    priority: Priority | None = None


class AssignIn(Body):
    staffId: str
    comment: str = Field(default="", max_length=500)


class StatusIn(Body):
    status: Literal["Under Review", "In Progress", "Resolved"]
    comment: str = Field(default="", max_length=1000)


class CommentIn(Body):
    comment: str = Field(min_length=2, max_length=1000)


class ConfirmIn(Body):
    resolved: bool
    comment: str = Field(default="", max_length=1000)


class FeedbackIn(Body):
    rating: int = Field(ge=1, le=5)
    comment: str = Field(default="", max_length=1000)
    isResolved: bool


class StaffIn(Body):
    name: str = Field(min_length=2, max_length=80)
    email: str = Field(pattern=r"^[^@\s]+@[^@\s]+\.[^@\s]+$")
    password: str = Field(min_length=8, max_length=64)
    department: str = Field(min_length=2, max_length=80)
    assignedCategories: list[str] = []


class StaffUpdateIn(Body):
    department: str | None = Field(default=None, min_length=2, max_length=80)
    assignedCategories: list[str] | None = None
    active: bool | None = None


class CategoryIn(Body):
    name: str = Field(min_length=2, max_length=50)
    active: bool = True
