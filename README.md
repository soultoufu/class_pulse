# 🎓 ClassPulse

> A real-time second-screen classroom app that lets students ask voice questions while professors control slides — all in sync, live.

---

## 📖 Table of Contents

- [Overview](#-overview)
- [Features](#-features)
- [Architecture](#-architecture)
- [Tech Stack](#-tech-stack)
- [Getting Started](#-getting-started)
  - [Prerequisites](#prerequisites)
  - [Backend Setup](#backend-setup)
  - [Frontend Setup](#frontend-setup)
- [How It Works](#-how-it-works)
- [Project Structure](#-project-structure)
- [API Reference](#-api-reference)
- [Environment Variables](#-environment-variables)

---

## 🌟 Overview

**ClassPulse** bridges the gap between professors and students during lectures. The professor uploads a PDF of their slides and controls the presentation from a dedicated view. Students follow along on their own devices and can ask questions by speaking — no typing required.

Questions are automatically transcribed, grouped by similarity using TF-IDF cosine similarity, and surfaced to the professor in real time so they can see which topics are causing the most confusion.

---

## ✨ Features

| Feature | Description |
|---|---|
| 📤 **PDF Upload** | Professor uploads slides as a PDF; each page is converted to a high-res image |
| 🖥️ **Live Slide Sync** | Students always see the same slide as the professor, updated instantly via WebSocket |
| 🎙️ **Voice Questions** | Students hold a mic button to ask questions — audio is streamed and transcribed live |
| 🤖 **AI Transcription** | Powered by Deepgram Nova-2 for fast, accurate speech-to-text |
| 🗂️ **Question Clustering** | Similar questions are automatically grouped so professors see trends, not noise |
| 👥 **Student Count** | Professor sees a live count of connected students |
| ⚡ **Real-time Everything** | WebSockets power slide control, student sync, and transcript delivery |

---

## 🏗️ Architecture

```
┌─────────────────────┐        WebSocket        ┌──────────────────────┐
│   Professor View    │ ◄─────────────────────► │                      │
│  (Flutter Web)      │                          │   FastAPI Backend    │
└─────────────────────┘        WebSocket         │   (Python)           │
                                                  │                      │
┌─────────────────────┐        WebSocket         │                      │
│   Student View      │ ◄─────────────────────► │                      │
│  (Flutter Web)      │                          └──────────┬───────────┘
│                     │  Audio Stream (WS)                  │
│  🎙️ Mic Button      │ ──────────────────────►             │ REST API
└─────────────────────┘                          ┌──────────▼───────────┐
                                                  │   Deepgram Nova-2    │
                                                  │  (Speech-to-Text)    │
                                                  └──────────────────────┘
```

**Flow:**
1. Professor uploads a PDF → backend converts it to images → all clients are notified
2. Professor navigates slides → slide index is broadcast to all connected students
3. Student presses mic → raw PCM audio is streamed to the backend → proxied live to Deepgram
4. Deepgram returns interim and final transcripts → clustered by topic → sent to professor

---

## 🛠️ Tech Stack

### Backend
| Package | Purpose |
|---|---|
| `FastAPI` | REST API + WebSocket server |
| `uvicorn` | ASGI server |
| `PyMuPDF (fitz)` | PDF → PNG conversion (no Poppler needed) |
| `httpx` | Async HTTP client for Deepgram REST API |
| `websockets` | Proxy audio stream to Deepgram's WebSocket |
| `python-dotenv` | Load environment variables from `.env` |

### Frontend
| Package | Purpose |
|---|---|
| `Flutter Web` | Cross-platform UI framework |
| `shadcn_ui` | Clean, modern UI component library |
| `flutter_riverpod` | Reactive state management |
| `web_socket_channel` | WebSocket client for slide sync & transcription |
| `record` | Microphone access and audio streaming |
| `file_picker` | PDF file selection for professor |

---

## 🚀 Getting Started

### Prerequisites

- **Python** 3.11+
- **Flutter** 3.41.0+ / **Dart** 3.11.0+
- A **Deepgram** API key — [get one free at deepgram.com](https://deepgram.com)

---

### Backend Setup

```bash
# 1. Navigate to the backend directory
cd backend

# 2. Create and activate a virtual environment
python -m venv venv

# Windows
venv\Scripts\activate
# macOS / Linux
source venv/bin/activate

# 3. Install dependencies
pip install -r requirements.txt

# 4. Create your environment file
cp .env.example .env
# Edit .env and add your Deepgram API key

# 5. Start the server
uvicorn main:app --reload --port 8000
```

The API will be available at `http://localhost:8000`.

---

### Frontend Setup

```bash
# 1. Navigate to the frontend directory
cd frontend

# 2. Install Flutter dependencies
flutter pub get

# 3. Run in Chrome (web)
flutter run -d chrome --web-port 8080
```

The app will be available at `http://localhost:8080`.

---

## 🎬 How It Works

### For the Professor
1. Open the app and select **"Professor"** mode
2. Upload your lecture slides as a **PDF**
3. Use the **← →** buttons to navigate slides — students follow automatically
4. Watch **incoming questions** appear in real time, grouped by topic
5. See the **live student count** in the corner

### For Students
1. Open the app and select **"Student"** mode
2. Your screen automatically syncs to the professor's current slide
3. Press and hold the **🎙️ mic button** to ask a question
4. Speak naturally — your question is transcribed and sent to the professor
5. A live transcript preview appears as you speak

---

## 📁 Project Structure

```
class_pulse/
├── backend/
│   ├── main.py              # All backend logic (FastAPI app)
│   ├── requirements.txt     # Python dependencies
│   ├── .env.example         # Environment variable template
│   └── slides/              # Temporary slide image storage
│
└── frontend/
    ├── lib/
    │   ├── main.dart                        # App entry point & routing
    │   ├── screens/
    │   │   ├── professor_control.dart       # Professor UI
    │   │   └── student_view.dart            # Student UI
    │   ├── widgets/
    │   │   ├── mic_button.dart              # Hold-to-record button
    │   │   ├── question_card.dart           # Displays a question cluster
    │   │   └── slide_viewer.dart            # Renders slide images
    │   ├── services/
    │   │   ├── api_service.dart             # REST API calls
    │   │   ├── audio_service.dart           # Microphone & streaming
    │   │   └── websocket_service.dart       # WebSocket management
    │   └── providers/
    │       ├── session_provider.dart        # Session state (slide index, total)
    │       ├── questions_provider.dart      # Question cluster state
    │       └── websocket_provider.dart      # WebSocket connection state
    ├── pubspec.yaml
    └── web/
        └── index.html
```

---

## 📡 API Reference

### REST Endpoints

| Method | Path | Description |
|---|---|---|
| `POST` | `/api/upload-pdf` | Upload a PDF and convert to slide images |
| `GET` | `/api/slides/{index}` | Serve a slide image by index (PNG) |
| `GET` | `/api/session` | Get current slide index and total count |
| `POST` | `/api/transcribe` | REST fallback: submit audio for transcription |

### WebSocket Endpoints

| Path | Role | Description |
|---|---|---|
| `/ws/professor` | Professor | Slide control and receive student events |
| `/ws/student` | Student | Receive slide sync updates |
| `/ws/transcribe` | Student | Stream raw PCM audio for live transcription |

#### WebSocket Message Types

**Professor → Server**
```json
{ "type": "next_slide" }
{ "type": "prev_slide" }
{ "type": "go_to_slide", "index": 3 }
```

**Server → Professor**
```json
{ "type": "slide_changed", "index": 2, "total": 10 }
{ "type": "student_count", "count": 24 }
{ "type": "question_cluster_update", "representative_transcript": "...", "count": 3, ... }
```

**Server → Student**
```json
{ "type": "sync", "index": 2, "total": 10 }
{ "type": "slide_changed", "index": 3, "total": 10 }
{ "type": "transcript_interim", "text": "partial words..." }
{ "type": "transcript_final", "text": "Complete sentence." }
```

---

## 🔑 Environment Variables

Create a `.env` file in the `backend/` directory:

```env
DEEPGRAM_API_KEY=your_deepgram_api_key_here
```

| Variable | Required | Description |
|---|---|---|
| `DEEPGRAM_API_KEY` | ✅ Yes | API key for Deepgram speech-to-text |

---

## 📝 Notes

- **Question Clustering** uses TF-IDF cosine similarity (no ML dependencies) with a similarity threshold of `0.45`. Questions asked within a 10-minute window on the same slide are eligible to be merged.
- **Audio format** is auto-detected from file headers (WAV, WebM, Ogg) with a raw PCM16 fallback.
- **PDF conversion** uses PyMuPDF at 2× zoom (144 DPI) for crisp slide images without requiring Poppler.
