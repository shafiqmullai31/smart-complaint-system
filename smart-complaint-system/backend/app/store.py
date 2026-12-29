"""Storage layer. The services only use this small interface, so the same
business logic runs on Cloud Firestore (real app) and in memory (tests)."""
import copy
import threading
import uuid

FIRST_TICKET = 1001


class MemoryStore:
    def __init__(self):
        self._data: dict[str, dict[str, dict]] = {}
        self._ticket = FIRST_TICKET - 1
        self._lock = threading.Lock()

    def new_id(self) -> str:
        return uuid.uuid4().hex

    def get(self, collection: str, doc_id: str) -> dict | None:
        doc = self._data.get(collection, {}).get(doc_id)
        return copy.deepcopy(doc)

    def set(self, collection: str, doc_id: str, data: dict) -> None:
        self._data.setdefault(collection, {})[doc_id] = copy.deepcopy(data)

    def update(self, collection: str, doc_id: str, changes: dict) -> None:
        self._data[collection][doc_id].update(copy.deepcopy(changes))

    def query(self, collection: str, **equals) -> list[dict]:
        return [
            copy.deepcopy(d)
            for d in list(self._data.get(collection, {}).values())
            if all(d.get(k) == v for k, v in equals.items())
        ]

    def next_ticket_number(self) -> int:
        with self._lock:
            self._ticket += 1
            return self._ticket


class FirestoreStore:
    """Only equality filters are used, so no composite indexes are needed."""

    def __init__(self):
        from firebase_admin import firestore

        self._firestore = firestore
        self.db = firestore.client()

    def new_id(self) -> str:
        return uuid.uuid4().hex

    def get(self, collection, doc_id):
        snap = self.db.collection(collection).document(doc_id).get()
        return snap.to_dict() if snap.exists else None

    def set(self, collection, doc_id, data):
        self.db.collection(collection).document(doc_id).set(data)

    def update(self, collection, doc_id, changes):
        self.db.collection(collection).document(doc_id).update(changes)

    def query(self, collection, **equals):
        from google.cloud.firestore_v1.base_query import FieldFilter

        ref = self.db.collection(collection)
        for key, value in equals.items():
            ref = ref.where(filter=FieldFilter(key, "==", value))
        return [snap.to_dict() for snap in ref.stream()]

    def next_ticket_number(self):
        ref = self.db.collection("counters").document("tickets")

        @self._firestore.transactional
        def increment(transaction):
            snap = ref.get(transaction=transaction)
            number = snap.to_dict()["last"] + 1 if snap.exists else FIRST_TICKET
            transaction.set(ref, {"last": number})
            return number

        return increment(self.db.transaction())
