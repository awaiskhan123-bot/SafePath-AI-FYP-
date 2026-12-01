# SafePath AI
### AI-Powered Multimodal Visual Navigation and Environmental Assistance System for Visually Impaired Users

<p align="center">
  **Empowering independent mobility through Artificial Intelligence, Computer Vision, and Intelligent Navigation.**
</p>

---

## Overview

**SafePath AI** is an AI-powered assistive navigation system designed to support visually impaired individuals in understanding their surroundings and navigating environments more independently.

The project combines computer vision, deep learning, mobile application development, and GPS-based navigation to provide environmental awareness and obstacle detection capabilities.

The system uses **YOLO11** for object detection, a **Python FastAPI backend** for AI inference, and a **Flutter-based mobile application** as its user-facing platform.

The long-term objective is to develop a multimodal assistive solution that can identify environmental objects, recognize potential hazards, and provide meaningful navigation assistance.

## Key Objectives

- Detect surrounding objects using deep learning.
- Identify environmental obstacles that may affect pedestrian mobility.
- Provide GPS-based destination search and navigation.
- Develop a mobile-first interface for assistive navigation.
- Explore depth estimation and object tracking for improved environmental awareness.
- Investigate voice assistance, audio warnings, and haptic feedback.
- Develop an intelligent coordination layer for prioritizing relevant hazards.

## System Architecture

The proposed architecture consists of three primary components:

| Component | Technology | Responsibility |
|---|---|---|
| Mobile Application | Flutter / Dart | User interface and mobile interaction |
| AI Backend | Python / FastAPI | Image processing and AI inference |
| Object Detection | YOLO11 | Environmental object detection |
| Navigation | GPS / OpenStreetMap ecosystem | Location and route-related functionality |
| Future AI Coordination | Agentic AI / LLM integration | Context-aware assistance and hazard prioritization |

### Architecture Workflow

1. The mobile application captures an image using the smartphone camera.
2. The image is sent to the FastAPI backend.
3. The YOLO11 model processes the image.
4. Detected objects and their associated information are returned through the API.
5. The mobile application presents the detection results.
6. GPS-based navigation functionality supports destination-related assistance.

Additional multimodal processing and intelligent hazard prioritization are planned for future development.

## Implemented Technologies

- **Python** – AI backend development.
- **YOLO11** – Deep-learning-based object detection.
- **FastAPI** – REST API development.
- **Flutter** – Cross-platform mobile application.
- **Dart** – Mobile application programming language.
- **GPS** – Location-based functionality.

## Current Implementation Status

| Feature | Status |
|---|---|
| YOLO11 model setup | Implemented |
| FastAPI backend | Implemented |
| Health-check endpoint | Implemented |
| Object detection endpoint | Implemented |
| Flutter mobile application | Under development |
| Camera-based detection integration | Implemented; continuous detection improvements ongoing |
| GPS destination search | Under development |
| Live navigation map improvements | Pending |
| Depth estimation | Planned |
| Object tracking | Planned |
| Voice assistance and text-to-speech | Planned |
| Haptic feedback | Planned |
| Agentic AI coordination | Planned |

*Development status reflects the project's current implementation stage and will be updated as features are completed and tested.*

## Backend API

The FastAPI backend currently provides the following endpoints:

| Endpoint | Method | Purpose |
|---|---|---|
| `/health` | GET | Checks backend and model status |
| `/detect` | POST | Processes an image and returns object detections |

### Local API Address

```text
http://127.0.0.1:8000
```

### API Documentation

When the backend is running, interactive API documentation is available at:

```text
http://127.0.0.1:8000/docs
```

## Getting Started

### Prerequisites

- Python 3.10 or compatible version
- Flutter SDK
- Dart SDK
- Android Studio or an Android emulator
- Git
- YOLO11 model weights

### 1. Clone the Repository

```bash
git clone https://github.com/YOUR_USERNAME/SafePath-AI.git
```

```bash
cd SafePath-AI
```

### 2. Set Up the Python Backend

Install the required Python dependencies according to the backend's requirements file.

```bash
pip install -r requirements.txt
```

Ensure the YOLO11 model weights are available in the configured model directory.

```text
models/
└── yolo11m.pt
```

Start the FastAPI server using the actual backend entry-point module:

```bash
uvicorn YOUR_MODULE:app --reload
```

Replace `YOUR_MODULE` with the Python filename containing the FastAPI application, without its `.py` extension.

### 3. Run the Flutter Application

Navigate to the Flutter application directory:

```bash
cd mobile_app
```

Install dependencies:

```bash
flutter pub get
```

Run the application:

```bash
flutter run
```

*Update the directory names and backend configuration to match the final repository structure.*

## Research and Development Direction

SafePath AI aims to explore a more context-aware approach to assistive navigation.

One of the proposed research directions is:

**Goal-Conditioned Uncertainty-Aware Multimodal Hazard Prioritization**

The idea is to prioritize detected hazards based on factors such as:

- User destination and intended route.
- Type of detected object.
- Estimated distance and potential collision risk.
- Detection confidence and uncertainty.
- Current environmental context.

This research direction is intended for future development and evaluation.

## Project Information

**Project Type:** Final Year Project (FYP)  
**Domain:** Artificial Intelligence and Machine Learning  
**Specialization:** Computer Vision and Assistive Technology  
**Academic Program:** Computer Engineering  
**Institution:** Bahauddin Zakariya University (BZU)  
**Project Duration:** 2023–2027

### Development Team

- **Muhammad Awais Afridi** – AI/ML and Agentic AI development.
- **Saif Ullah** – Project development and collaboration.

## Future Enhancements

- Real-time object tracking.
- Monocular depth estimation.
- Distance-aware obstacle detection.
- Context-aware hazard prioritization.
- Voice-command-based interaction.
- Text-to-speech environmental warnings.
- Haptic navigation feedback.
- Improved GPS route visualization.
- Multimodal AI coordination.

## Disclaimer

SafePath AI is an academic research and development project. It is not a certified mobility aid and should not replace a white cane, guide dog, or established mobility assistance practices. Its detection and navigation capabilities require further testing and validation before real-world safety-critical use.

## License

License to be determined.

---

**SafePath AI — Building more accessible and intelligent navigation through AI.**