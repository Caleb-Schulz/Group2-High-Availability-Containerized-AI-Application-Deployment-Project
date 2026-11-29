import os
import time
from pathlib import Path

import httpx
from fastapi import FastAPI, HTTPException
from fastapi.responses import FileResponse
from pydantic import BaseModel
from qdrant_client import QdrantClient

OLLAMA_URL = os.getenv("OLLAMA_URL", "http://localhost:11434")
QDRANT_URL = os.getenv("QDRANT_URL", "http://localhost:6333")
COLLECTION = os.getenv("COLLECTION_NAME", "knowledge_base")
EMBED_MODEL = os.getenv("EMBED_MODEL", "nomic-embed-text")
LLM_MODEL = os.getenv("LLM_MODEL", "qwen-rag")
TOP_K = int(os.getenv("TOP_K", "4"))

UNAVAILABLE = "Assistant Unavailable"

app = FastAPI(title="Group 2 Fairy Tale Assistant")
qdrant = QdrantClient(url=QDRANT_URL)

STATIC_DIR = Path(__file__).parent / "static"


@app.get("/")
def index():
    return FileResponse(STATIC_DIR / "index.html")


class Question(BaseModel):
    question: str


def embed(text: str) -> list[float]:
    r = httpx.post(f"{OLLAMA_URL}/api/embed",
                   json={"model": EMBED_MODEL, "input": text}, timeout=30)
    r.raise_for_status()
    return r.json()["embeddings"][0]


def build_prompt(question: str, hits) -> str:
    context = "\n\n".join(f"[{h.payload['source']}]\n{h.payload['content']}" for h in hits)
    return (
        "You are a helpful assistant for a collection of Grimm's fairy tales.\n"
        "Answer the question using ONLY the context below. If the answer is not in the "
        "context, say \"I don't know based on the documents.\" Keep the answer short.\n\n"
        f"Context:\n{context}\n\nQuestion: {question}\nAnswer:"
    )


@app.post("/api/ask")
def ask(q: Question):
    start = time.time()
    try:
        vector = embed(q.question)
        hits = qdrant.query_points(COLLECTION, query=vector,
                                   limit=TOP_K, with_payload=True).points
        r = httpx.post(f"{OLLAMA_URL}/api/chat", timeout=300, json={
            "model": LLM_MODEL,
            "messages": [{"role": "user", "content": build_prompt(q.question, hits)}],
            "stream": False,
            "think": False,
            "options": {"temperature": 0.3},
        })
        r.raise_for_status()
    except Exception:
        raise HTTPException(status_code=503, detail=UNAVAILABLE)

    data = r.json()
    return {
        "answer": data["message"]["content"].strip(),
        "sources": sorted({h.payload["source"] for h in hits}),
        "chunks": [{"source": h.payload["source"], "score": round(h.score, 3)} for h in hits],
        "stats": {
            "total_seconds": round(time.time() - start, 2),
            "tokens_per_second": round(data["eval_count"] / (data["eval_duration"] / 1e9), 2),
        },
    }