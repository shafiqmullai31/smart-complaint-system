# AI-Based Smart Complaint and Problem-Solving System
*Project report. Fill in the items in [brackets].*

Student(s): [names, register numbers]  Guide: [name]  College: [name]  Year: [year]

## Abstract
College complaints are often reported verbally or on paper, so they are delayed,
duplicated or lost. This project provides a mobile and web system in which a
locally hosted AI first suggests safe troubleshooting steps and, if the problem
remains, creates a categorised and prioritised ticket. Administrators assign
tickets to staff, and students follow progress until closure. Only free tools
are used and complaint text is not sent to any paid AI service.

## Problem statement and objectives
Manual handling gives students no visibility and gives management no data.
Objectives: offer quick self-help; register and track complaints; classify them
automatically; detect similar ones; enforce role-based access; report trends.

## Existing and proposed system
Existing: registers, phone calls, messaging groups; no ticket number, history or
analytics. Proposed: one ticket per issue, a full timeline, notifications,
AI assistance and reports.

## Requirements
Functional: authentication with three roles; AI chat; complaint registration;
assignment; status tracking; notifications; feedback; analytics.
Non-functional: easy to use, secure, free of cost, works when the AI model is
unavailable.

Software: Flutter, Dart, Python, FastAPI, Firebase Authentication, Cloud
Firestore, Ollama (Llama 3.2), Sentence Transformers (all-MiniLM-L6-v2).
Hardware: a computer with at least 8 GB RAM is recommended; an Android phone or emulator.

## Design
See `ARCHITECTURE.md` for the architecture diagram, screen flow, status rules,
database design and security, and `API.md` for the interface.

## Modules
Authentication; AI chatbot; complaint registration; classification; solution
recommendation; similar complaint detection; tracking; staff management; admin
dashboard; notifications; feedback and analytics.

## Method
*Classification:* the complaint and a short description of each category are
converted to vectors; the category with the highest cosine similarity is
suggested, or "Other" if all scores are low. *Priority:* keyword rules.
*Chat:* a language model guided by a safety prompt and a curated tip list.

## Testing and results
Automated API tests cover the complete workflow, access control, status rules,
escalation and AI fallbacks. [Add your manual test table and screenshots.]

To report classification accuracy, write at least 50 sample complaints with the
correct category, run them through `POST /ai/classify`, and record
correct / total here: [result]. State that your sample is small.

## Limitations
Keyword-based priority; no push notifications; no photo upload; AI suggestions
can be wrong; designed for a single server.

## Future scope
Push notifications, photo attachments, Tamil and Hindi support, automatic staff
suggestion by workload, hosted deployment over HTTPS.

## Conclusion
[Write after testing on your setup.]

## References
Flutter, FastAPI, Firebase, Ollama and Sentence Transformers official
documentation. Reimers and Gurevych (2019), "Sentence-BERT: Sentence Embeddings
using Siamese BERT-Networks", EMNLP.
