"""All AI features. Each one works (more simply) if its model is unavailable."""
import logging
import math
import os
import re

import httpx

from .knowledge import ESCALATION_REPLY, EXAMPLES, TIPS, is_hazard

log = logging.getLogger(__name__)

SYSTEM_PROMPT = (
    "You are a college help-desk assistant. Reply in simple English, under 120 words. "
    "Give 2 or 3 safe troubleshooting steps and ask one short follow-up question. "
    "Never tell the student to open, repair or rewire equipment, or bypass any "
    "security. You cannot create tickets or contact anyone yourself; the student can "
    "press the 'Register Complaint' button. Finish by asking if the problem is solved."
)


def cosine(a, b) -> float:
    dot = sum(x * y for x, y in zip(a, b))
    norm = math.sqrt(sum(x * x for x in a)) * math.sqrt(sum(y * y for y in b))
    return dot / norm if norm else 0.0


def words(text: str) -> set[str]:
    stop = {"the", "is", "are", "my", "in", "on", "a", "an", "not", "and", "of",
            "to", "it", "working", "problem", "issue", "there", "no", "since"}
    text = text.lower().replace("wi-fi", "wifi")
    return set(re.findall(r"[a-z0-9]+", text)) - stop


def load_embedder():
    """Return text -> vectors using Sentence Transformers, or None."""
    name = os.getenv("EMBEDDING_MODEL", "sentence-transformers/all-MiniLM-L6-v2")
    try:
        from sentence_transformers import SentenceTransformer

        model = SentenceTransformer(name)
    except Exception as error:  # not installed, or first download failed
        log.warning("Embeddings unavailable, using keyword matching: %s", error)
        return None
    return lambda texts: model.encode(texts).tolist()


class AIService:
    def __init__(self, embedder=None, ollama_url: str | None = None,
                 model: str = "llama3.2:3b", client: httpx.Client | None = None):
        self.embedder = embedder
        self.ollama_url = ollama_url
        self.model = model
        self.client = client or httpx.Client(timeout=90)
        self._example_vectors = None

    # ---- classification -------------------------------------------------
    def classify(self, text: str) -> dict:
        category, confidence, method = self._category(text)
        return {
            "category": category,
            "priority": self.priority(text),
            "confidence": round(confidence, 2),
            "method": method,
        }

    def _category(self, text: str) -> tuple[str, float, str]:
        names = list(EXAMPLES)
        if self.embedder:
            if self._example_vectors is None:
                self._example_vectors = self.embedder([EXAMPLES[n] for n in names])
            vector = self.embedder([text])[0]
            scores = [cosine(vector, v) for v in self._example_vectors]
            best = max(range(len(names)), key=scores.__getitem__)
            if scores[best] >= 0.2:
                return names[best], scores[best], "embeddings"
            return "Other", scores[best], "embeddings"
        tokens = words(text)
        counts = {n: len(tokens & words(EXAMPLES[n])) for n in names}
        # "Hostel Wi-Fi" is a Wi-Fi fault: on a tie, the fault beats the place.
        places = {"Hostel", "Classroom", "Laboratory", "Library"}
        best = max(names, key=lambda n: (counts[n], n not in places))
        if counts[best] == 0:
            return "Other", 0.0, "keywords"
        return best, counts[best] / sum(counts.values()), "keywords"

    @staticmethod
    def priority(text: str) -> str:
        """Transparent rules: easy to explain and to check in a viva."""
        low = text.lower()
        if is_hazard(low) or re.search(r"\b(urgent|emergency|flood\w*|exam)\b", low):
            return "High"
        if re.search(r"\b(suggestion|request|minor|whenever|would like)\b", low):
            return "Low"
        return "Medium"

    # ---- chat ------------------------------------------------------------
    def reply(self, history: list[dict]) -> dict:
        """history: [{role: 'user'|'assistant', content: str}], newest last."""
        student_text = " ".join(m["content"] for m in history if m["role"] == "user")
        latest = history[-1]["content"]
        category = self._category(student_text)[0]
        if is_hazard(student_text):
            return {"reply": ESCALATION_REPLY, "category": category,
                    "suggestions": [], "escalate": True, "source": "safety-rule"}

        tips = TIPS.get(category, TIPS["Other"])
        answer = self._ask_ollama(history, category, tips)
        source = "ollama"
        # Model output is untrusted: reject replies that look dangerous.
        if not answer or re.search(r"\b(rewire|open the (panel|fuse|socket)|bypass)\b",
                                   answer, re.IGNORECASE):
            source = "knowledge-base"
            if re.search(r"\b(other|everyone|all of|friends|whole)\b", latest, re.IGNORECASE):
                answer = ("Since others are affected too, this likely needs staff "
                          "attention. Please tap 'Register Complaint'.")
            else:
                steps = "\n".join(f"- {t}" for t in tips)
                answer = (f"Please try these steps:\n{steps}\n"
                          "Is anyone else affected? Did this solve the problem?")
        return {"reply": answer[:1500], "category": category, "suggestions": tips,
                "escalate": False, "source": source}

    def _ask_ollama(self, history, category, tips) -> str | None:
        if not self.ollama_url:
            return None
        system = f"{SYSTEM_PROMPT}\nLikely category: {category}. Safe tips: {' '.join(tips)}"
        try:
            response = self.client.post(f"{self.ollama_url}/api/chat", json={
                "model": self.model,
                "stream": False,
                "messages": [{"role": "system", "content": system}, *history[-8:]],
            })
            response.raise_for_status()
            return response.json()["message"]["content"].strip() or None
        except (httpx.HTTPError, KeyError, TypeError, ValueError) as error:
            log.warning("Ollama unavailable: %s", error)
            return None

    # ---- similarity ------------------------------------------------------
    def similar(self, text: str, complaints: list[dict], limit: int = 3) -> list[tuple[float, dict]]:
        if not complaints:
            return []
        texts = [f"{c['title']}. {c['description']}" for c in complaints]
        if self.embedder:
            vectors = self.embedder([text, *texts])
            scores = [cosine(vectors[0], v) for v in vectors[1:]]
            threshold = 0.5
        else:
            query = words(text)
            scores = [len(query & words(t)) / len(query | words(t)) if query | words(t) else 0
                      for t in texts]
            threshold = 0.15
        ranked = sorted(zip(scores, complaints), key=lambda p: p[0], reverse=True)
        return [(s, c) for s, c in ranked[:limit] if s >= threshold]
