import os
import re
import json
import math
import shutil
import asyncio
import uuid
from collections import Counter
from datetime import datetime, timezone, timedelta
from dataclasses import dataclass, field
from typing import Optional

import fitz  # PyMuPDF
import httpx
import websockets
from dotenv import load_dotenv
from fastapi import FastAPI, WebSocket, WebSocketDisconnect, UploadFile, File, Form
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import FileResponse

load_dotenv()

DEEPGRAM_API_KEY = os.getenv("DEEPGRAM_API_KEY", "")
SLIDES_DIR = os.path.join(os.path.dirname(__file__), "slides")
os.makedirs(SLIDES_DIR, exist_ok=True)

# Deepgram streaming options — used for the live WebSocket transcription
DEEPGRAM_STREAM_OPTIONS = {
    "model": "nova-2",
    "language": "en",
    "smart_format": "true",
    "interim_results": "true",
    "profanity_filter": "true",
    "endpointing": "300",
    "encoding": "linear16",
    "sample_rate": "16000",
    "channels": "1",
}

app = FastAPI(title="ClassPulse Backend")

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)


# ---------------------------------------------------------------------------
# Session State
# ---------------------------------------------------------------------------

@dataclass
class SessionState:
    current_slide_index: int = 0
    total_slides: int = 0
    slide_image_paths: list[str] = field(default_factory=list)


session = SessionState()


# ---------------------------------------------------------------------------
# Connection Manager
# ---------------------------------------------------------------------------

class ConnectionManager:
    def __init__(self):
        self.professor_connections: list[WebSocket] = []
        self.student_connections: list[WebSocket] = []

    async def connect_professor(self, ws: WebSocket):
        await ws.accept()
        self.professor_connections.append(ws)

    async def connect_student(self, ws: WebSocket):
        await ws.accept()
        self.student_connections.append(ws)
        # Send current state on connect
        await ws.send_text(json.dumps({
            "type": "sync",
            "index": session.current_slide_index,
            "total": session.total_slides,
        }))
        # Notify professor of updated student count
        await self.broadcast_to_professor({
            "type": "student_count",
            "count": len(self.student_connections),
        })

    def disconnect(self, ws: WebSocket):
        if ws in self.professor_connections:
            self.professor_connections.remove(ws)
        if ws in self.student_connections:
            self.student_connections.remove(ws)

    async def broadcast_to_students(self, message: dict):
        dead: list[WebSocket] = []
        for ws in self.student_connections:
            try:
                await ws.send_text(json.dumps(message))
            except Exception:
                dead.append(ws)
        for ws in dead:
            self.disconnect(ws)

    async def broadcast_to_professor(self, message: dict):
        dead: list[WebSocket] = []
        for ws in self.professor_connections:
            try:
                await ws.send_text(json.dumps(message))
            except Exception:
                dead.append(ws)
        for ws in dead:
            self.disconnect(ws)

    async def broadcast_to_all(self, message: dict):
        await self.broadcast_to_students(message)
        await self.broadcast_to_professor(message)


manager = ConnectionManager()


# ---------------------------------------------------------------------------
# Question Clustering — TF-IDF cosine similarity (stdlib only)
# ---------------------------------------------------------------------------

STOP_WORDS = frozenset({
    "a", "an", "the", "is", "are", "was", "were", "be", "been", "being",
    "have", "has", "had", "do", "does", "did", "will", "would", "could",
    "should", "may", "might", "can", "shall", "to", "of", "in", "for",
    "on", "with", "at", "by", "from", "as", "into", "through", "during",
    "before", "after", "about", "between", "but", "and", "or", "not", "no",
    "so", "if", "then", "than", "too", "very", "just", "how", "what",
    "when", "where", "who", "which", "why", "this", "that", "it", "i",
    "me", "my", "we", "our", "you", "your", "he", "she", "they", "them",
})

SIMILARITY_THRESHOLD = 0.45
CLUSTER_TIME_WINDOW = timedelta(minutes=10)


def tokenize(text: str) -> list[str]:
    """Lowercase, strip punctuation, remove stop words."""
    words = re.findall(r"[a-z0-9]+", text.lower())
    return [w for w in words if w not in STOP_WORDS]


def tf_vector(tokens: list[str]) -> Counter:
    """Term-frequency vector."""
    return Counter(tokens)


def cosine_similarity(v1: Counter, v2: Counter) -> float:
    """Cosine similarity between two Counter vectors."""
    if not v1 or not v2:
        return 0.0
    intersection = set(v1.keys()) & set(v2.keys())
    dot = sum(v1[t] * v2[t] for t in intersection)
    mag1 = math.sqrt(sum(c * c for c in v1.values()))
    mag2 = math.sqrt(sum(c * c for c in v2.values()))
    if mag1 == 0 or mag2 == 0:
        return 0.0
    return dot / (mag1 * mag2)


@dataclass
class ClusterMember:
    transcript: str
    timestamp: str  # ISO-8601


@dataclass
class QuestionCluster:
    cluster_id: str
    representative_transcript: str
    slide_index: int
    created_at: datetime
    updated_at: datetime
    member_questions: list[ClusterMember] = field(default_factory=list)
    tf_vec: Counter = field(default_factory=Counter)

    @property
    def count(self) -> int:
        return len(self.member_questions)

    def to_broadcast(self, timestamp: str) -> dict:
        """Serialize to the WebSocket message payload."""
        return {
            "type": "question_cluster_update",
            "cluster_id": self.cluster_id,
            "representative_transcript": self.representative_transcript,
            "slide_index": self.slide_index,
            "count": self.count,
            "member_questions": [
                {"transcript": m.transcript, "timestamp": m.timestamp}
                for m in self.member_questions
            ],
            "timestamp": timestamp,
        }


class QuestionClusterManager:
    """Groups similar student questions using TF-IDF cosine similarity."""

    def __init__(self):
        self.clusters: list[QuestionCluster] = []
        self.doc_freq: Counter = Counter()
        self.total_questions: int = 0

    def reset(self):
        self.clusters.clear()
        self.doc_freq.clear()
        self.total_questions = 0

    def add_question(
        self, transcript: str, slide_index: int, timestamp: str
    ) -> QuestionCluster:
        tokens = tokenize(transcript)
        tf = tf_vector(tokens)
        now = datetime.now(timezone.utc)

        # Update document frequency
        self.total_questions += 1
        for token in set(tokens):
            self.doc_freq[token] += 1

        # Compute IDF-weighted vector for the new question
        new_tfidf: Counter = Counter()
        for token, freq in tf.items():
            idf = math.log(self.total_questions / self.doc_freq.get(token, 1))
            new_tfidf[token] = freq * idf

        # Find best matching cluster (same slide, within time window)
        best_cluster: Optional[QuestionCluster] = None
        best_score = 0.0

        for cluster in self.clusters:
            if cluster.slide_index != slide_index:
                continue
            if now - cluster.created_at > CLUSTER_TIME_WINDOW:
                continue

            # Recompute cluster TF-IDF with current IDF values
            cluster_tfidf: Counter = Counter()
            for token, freq in cluster.tf_vec.items():
                idf = math.log(
                    self.total_questions / self.doc_freq.get(token, 1)
                )
                cluster_tfidf[token] = freq * idf

            score = cosine_similarity(new_tfidf, cluster_tfidf)
            if score > best_score:
                best_score = score
                best_cluster = cluster

        member = ClusterMember(transcript=transcript, timestamp=timestamp)

        if best_cluster and best_score >= SIMILARITY_THRESHOLD:
            # Merge into existing cluster
            best_cluster.member_questions.append(member)
            best_cluster.updated_at = now
            # Use longest transcript as representative (most complete)
            longest = max(
                best_cluster.member_questions, key=lambda m: len(m.transcript)
            )
            best_cluster.representative_transcript = longest.transcript
            print(
                f"[Clustering] Merged into cluster {best_cluster.cluster_id} "
                f"(score={best_score:.2f}, count={best_cluster.count})"
            )
            return best_cluster
        else:
            # Create new cluster
            cluster = QuestionCluster(
                cluster_id=str(uuid.uuid4())[:8],
                representative_transcript=transcript,
                slide_index=slide_index,
                created_at=now,
                updated_at=now,
                member_questions=[member],
                tf_vec=tf,
            )
            self.clusters.append(cluster)
            print(
                f"[Clustering] New cluster {cluster.cluster_id} "
                f"(score={best_score:.2f})"
            )
            return cluster


cluster_manager = QuestionClusterManager()


# ---------------------------------------------------------------------------
# PDF Conversion
# ---------------------------------------------------------------------------

def convert_pdf_to_images(pdf_path: str, output_dir: str) -> list[str]:
    """Convert each page of a PDF to a PNG image using PyMuPDF."""
    doc = fitz.open(pdf_path)
    paths: list[str] = []
    zoom = 2.0  # 144 DPI
    mat = fitz.Matrix(zoom, zoom)
    for i in range(len(doc)):
        page = doc.load_page(i)
        pix = page.get_pixmap(matrix=mat)
        out_path = os.path.join(output_dir, f"slide_{i}.png")
        pix.save(out_path)
        paths.append(out_path)
    doc.close()
    return paths


# ---------------------------------------------------------------------------
# Deepgram Transcription — REST fallback
# ---------------------------------------------------------------------------

def _detect_audio_content_type(audio_bytes: bytes) -> tuple[str, dict]:
    """Detect audio format from header bytes and return Content-Type + Deepgram params."""
    if audio_bytes[:4] == b"RIFF" and audio_bytes[8:12] == b"WAVE":
        return "audio/wav", {}
    if audio_bytes[:4] == b"\x1a\x45\xdf\xa3":
        return "audio/webm", {}
    if audio_bytes[:4] == b"OggS":
        return "audio/ogg", {}
    return "audio/raw", {
        "encoding": "linear16",
        "sample_rate": "16000",
        "channels": "1",
    }


async def transcribe_audio(audio_bytes: bytes) -> str:
    """Send audio bytes to Deepgram REST API and return the transcript."""
    if not DEEPGRAM_API_KEY:
        return "[Deepgram API key not configured]"

    content_type, extra_params = _detect_audio_content_type(audio_bytes)
    params = {
        "model": "nova-2",
        "language": "en",
        "smart_format": "true",
        "profanity_filter": "true",
    }
    params.update(extra_params)

    print(f"[Deepgram REST] Sending {len(audio_bytes)} bytes as {content_type}")

    async with httpx.AsyncClient() as client:
        response = await client.post(
            "https://api.deepgram.com/v1/listen",
            params=params,
            headers={
                "Authorization": f"Token {DEEPGRAM_API_KEY}",
                "Content-Type": content_type,
            },
            content=audio_bytes,
            timeout=30.0,
        )

    if response.status_code != 200:
        print(f"[Deepgram REST] Error {response.status_code}: {response.text}")
        return f"[Transcription error: {response.status_code}]"

    result = response.json()
    try:
        transcript = result["results"]["channels"][0]["alternatives"][0]["transcript"]
        print(f"[Deepgram REST] Transcript: {transcript}")
        return transcript
    except (KeyError, IndexError):
        print(f"[Deepgram REST] Unexpected response: {result}")
        return "[No transcript returned]"


# ---------------------------------------------------------------------------
# REST Endpoints
# ---------------------------------------------------------------------------

@app.post("/api/upload-pdf")
async def upload_pdf(file: UploadFile = File(...)):
    """Upload a PDF, convert to slide images, reset session."""
    for f in os.listdir(SLIDES_DIR):
        fp = os.path.join(SLIDES_DIR, f)
        if os.path.isfile(fp):
            os.remove(fp)

    tmp_path = os.path.join(SLIDES_DIR, "temp_upload.pdf")
    with open(tmp_path, "wb") as buf:
        shutil.copyfileobj(file.file, buf)

    paths = convert_pdf_to_images(tmp_path, SLIDES_DIR)
    os.remove(tmp_path)

    session.current_slide_index = 0
    session.total_slides = len(paths)
    session.slide_image_paths = paths
    cluster_manager.reset()

    await manager.broadcast_to_all({
        "type": "session_reset",
        "total": session.total_slides,
    })

    slide_urls = [f"/api/slides/{i}" for i in range(len(paths))]
    return {"total_slides": len(paths), "slide_urls": slide_urls}


@app.get("/api/slides/{index}")
async def get_slide(index: int):
    """Serve a slide image by index."""
    if index < 0 or index >= session.total_slides:
        return {"error": "Slide index out of range"}, 404
    path = session.slide_image_paths[index]
    return FileResponse(path, media_type="image/png")


@app.get("/api/session")
async def get_session():
    """Return current session state."""
    return {
        "current_slide_index": session.current_slide_index,
        "total_slides": session.total_slides,
    }


@app.post("/api/transcribe")
async def transcribe(
    audio: UploadFile = File(...),
    slide_context: str = Form(""),
):
    """REST fallback: receive complete audio, transcribe, relay to professor."""
    audio_bytes = await audio.read()
    print(f"[Transcribe REST] Received {len(audio_bytes)} bytes, slide_context='{slide_context}'")
    transcript = await transcribe_audio(audio_bytes)

    slide_index = session.current_slide_index
    try:
        slide_index = int(slide_context.replace("Slide ", "").strip())
    except (ValueError, AttributeError):
        pass

    timestamp = datetime.now(timezone.utc).isoformat()

    cluster = cluster_manager.add_question(transcript, slide_index, timestamp)
    await manager.broadcast_to_professor(cluster.to_broadcast(timestamp))

    return {"transcript": transcript, "slide_index": slide_index}


# ---------------------------------------------------------------------------
# WebSocket Endpoints — Slide Sync
# ---------------------------------------------------------------------------

@app.websocket("/ws/professor")
async def ws_professor(ws: WebSocket):
    await manager.connect_professor(ws)
    await ws.send_text(json.dumps({
        "type": "sync",
        "index": session.current_slide_index,
        "total": session.total_slides,
    }))
    await ws.send_text(json.dumps({
        "type": "student_count",
        "count": len(manager.student_connections),
    }))
    try:
        while True:
            data = await ws.receive_text()
            message = json.loads(data)
            msg_type = message.get("type", "")

            if msg_type == "next_slide":
                if session.current_slide_index < session.total_slides - 1:
                    session.current_slide_index += 1
                await manager.broadcast_to_all({
                    "type": "slide_changed",
                    "index": session.current_slide_index,
                    "total": session.total_slides,
                })

            elif msg_type == "prev_slide":
                if session.current_slide_index > 0:
                    session.current_slide_index -= 1
                await manager.broadcast_to_all({
                    "type": "slide_changed",
                    "index": session.current_slide_index,
                    "total": session.total_slides,
                })

            elif msg_type == "go_to_slide":
                idx = message.get("index", 0)
                if 0 <= idx < session.total_slides:
                    session.current_slide_index = idx
                await manager.broadcast_to_all({
                    "type": "slide_changed",
                    "index": session.current_slide_index,
                    "total": session.total_slides,
                })

    except WebSocketDisconnect:
        manager.disconnect(ws)


@app.websocket("/ws/student")
async def ws_student(ws: WebSocket):
    await manager.connect_student(ws)
    try:
        while True:
            await ws.receive_text()
    except WebSocketDisconnect:
        manager.disconnect(ws)
        await manager.broadcast_to_professor({
            "type": "student_count",
            "count": len(manager.student_connections),
        })


# ---------------------------------------------------------------------------
# WebSocket Endpoint — Live Deepgram Streaming Transcription
# ---------------------------------------------------------------------------

@app.websocket("/ws/transcribe")
async def ws_transcribe(ws: WebSocket):
    """
    Student streams raw PCM audio chunks over this WebSocket.
    This endpoint proxies them to Deepgram's streaming WebSocket and
    relays interim/final transcripts back to the student and professor.

    Protocol:
      Student -> Server (binary):  raw PCM16 audio chunks
      Student -> Server (text):    JSON control messages:
        {"type": "start", "slide_index": 3}   — begin a new question
        {"type": "stop"}                       — finish recording

      Server -> Student (text):    JSON transcript updates:
        {"type": "transcript_interim", "text": "partial words..."}
        {"type": "transcript_final", "text": "Complete sentence."}
        {"type": "transcript_done"}            — Deepgram connection closed
        {"type": "error", "message": "..."}
    """
    await ws.accept()

    if not DEEPGRAM_API_KEY:
        await ws.send_text(json.dumps({
            "type": "error",
            "message": "Deepgram API key not configured",
        }))
        await ws.close()
        return

    # Build Deepgram streaming URL with query params
    params = "&".join(f"{k}={v}" for k, v in DEEPGRAM_STREAM_OPTIONS.items())
    dg_url = f"wss://api.deepgram.com/v1/listen?{params}"

    slide_index = session.current_slide_index
    dg_ws = None
    final_transcript_parts: list[str] = []

    async def listen_deepgram():
        """Receive transcripts from Deepgram and forward to student + professor."""
        nonlocal final_transcript_parts
        try:
            async for msg in dg_ws:
                data = json.loads(msg)
                # Check if this is a transcript result
                if data.get("type") == "Results":
                    channel = data.get("channel", {})
                    alternatives = channel.get("alternatives", [])
                    if not alternatives:
                        continue
                    transcript_text = alternatives[0].get("transcript", "")
                    is_final = data.get("is_final", False)

                    if not transcript_text:
                        continue

                    if is_final:
                        final_transcript_parts.append(transcript_text)
                        # Send final segment to student
                        await ws.send_text(json.dumps({
                            "type": "transcript_final",
                            "text": transcript_text,
                        }))
                        # Also send interim update to professor with full text so far
                        full_so_far = " ".join(final_transcript_parts)
                        await manager.broadcast_to_professor({
                            "type": "transcript_interim",
                            "text": full_so_far,
                            "slide_index": slide_index,
                            "is_final": False,
                        })
                        print(f"[Deepgram Stream] Final segment: {transcript_text}")
                    else:
                        # Interim — send to student only for live feedback
                        await ws.send_text(json.dumps({
                            "type": "transcript_interim",
                            "text": transcript_text,
                        }))
        except websockets.exceptions.ConnectionClosed:
            pass
        except Exception as e:
            print(f"[Deepgram Stream] Listener error: {e}")

    try:
        # Connect to Deepgram streaming WebSocket
        extra_headers = {"Authorization": f"Token {DEEPGRAM_API_KEY}"}
        dg_ws = await websockets.connect(dg_url, additional_headers=extra_headers)
        print(f"[Deepgram Stream] Connected to Deepgram streaming API")

        # Start listening to Deepgram in the background
        listener_task = asyncio.create_task(listen_deepgram())

        # Receive audio chunks from student and forward to Deepgram
        while True:
            message = await ws.receive()

            if message["type"] == "websocket.receive":
                if "bytes" in message and message["bytes"]:
                    # Binary data = raw PCM audio chunk → forward to Deepgram
                    await dg_ws.send(message["bytes"])
                elif "text" in message and message["text"]:
                    # Text = JSON control message
                    ctrl = json.loads(message["text"])
                    ctrl_type = ctrl.get("type", "")

                    if ctrl_type == "start":
                        slide_index = ctrl.get("slide_index", session.current_slide_index)
                        final_transcript_parts = []
                        print(f"[Deepgram Stream] Student started recording (slide {slide_index})")

                    elif ctrl_type == "stop":
                        print(f"[Deepgram Stream] Student stopped recording")
                        # Send empty byte to signal end-of-stream to Deepgram
                        # then close the Deepgram connection gracefully
                        try:
                            await dg_ws.send(json.dumps({"type": "CloseStream"}))
                        except Exception:
                            pass
                        break

    except WebSocketDisconnect:
        print(f"[Deepgram Stream] Student disconnected")
    except Exception as e:
        print(f"[Deepgram Stream] Error: {e}")
        try:
            await ws.send_text(json.dumps({"type": "error", "message": str(e)}))
        except Exception:
            pass
    finally:
        # Clean up Deepgram connection
        if dg_ws:
            try:
                await dg_ws.close()
            except Exception:
                pass

        # Wait for listener to finish processing remaining messages
        if listener_task and not listener_task.done():
            listener_task.cancel()
            try:
                await listener_task
            except (asyncio.CancelledError, Exception):
                pass

        # Build final complete transcript and send as a clustered question
        full_transcript = " ".join(final_transcript_parts).strip()
        if full_transcript:
            timestamp = datetime.now(timezone.utc).isoformat()
            cluster = cluster_manager.add_question(
                full_transcript, slide_index, timestamp
            )
            await manager.broadcast_to_professor(
                cluster.to_broadcast(timestamp)
            )
            print(f"[Deepgram Stream] Final question: '{full_transcript}' (slide {slide_index})")

        # Signal student that transcription is done
        try:
            await ws.send_text(json.dumps({"type": "transcript_done"}))
        except Exception:
            pass

        print(f"[Deepgram Stream] Session ended")
