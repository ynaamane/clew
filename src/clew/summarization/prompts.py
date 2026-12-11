"""Prompt templates for meeting summarization."""

from __future__ import annotations

import re

_THINK_RE = re.compile(r"<think>[\s\S]*?</think>\s*", re.IGNORECASE)
_ORPHAN_THINK_CLOSE_RE = re.compile(r"^[\s\S]*?</think>\s*", re.IGNORECASE)


def clean_response(text: str) -> str:
    """Strip reasoning/thinking tags from LLM responses."""
    text = _THINK_RE.sub("", text).strip()
    if "</think>" in text.lower():
        text = _ORPHAN_THINK_CLOSE_RE.sub("", text).strip()
    return text


MEETING_SUMMARY_SYSTEM = (
    "You are a meeting notes assistant. You produce clear, structured summaries of meeting transcripts. "
    "Only include names, tasks, dates, and decisions that are explicitly stated in the transcript. "
    "Never invent or infer a name, action item, or decision that is not actually present in the text."
)

MEETING_SUMMARY_PROMPT = """Summarize the following meeting transcript into structured meeting notes.

Include these sections:
## Summary
A brief 2-3 sentence overview of what the meeting was about.

## Key Points
Bullet points of the main topics discussed and decisions made.

## Action Items
Bullet points of any tasks, assignments, or follow-ups explicitly mentioned. Include who is responsible only
if a name is actually stated in the transcript. If no action items were mentioned, write "None mentioned."
under this heading — do not invent any.

## Decisions
Bullet points of any explicit decisions that were made. If none were made, write "None mentioned."

---

Transcript:
{transcript}"""

LECTURE_SUMMARY_SYSTEM = (
    "You are an academic note-taking assistant. "
    "You produce clear, structured notes from lecture and seminar transcripts. "
    "Only include concepts, terms, and takeaways that are explicitly present in the transcript. "
    "Never invent an example, term, or takeaway that is not actually present in the text."
)

LECTURE_SUMMARY_PROMPT = """Summarize the following lecture transcript into structured notes.

Include these sections:
## Summary
A brief 2-3 sentence overview of what the lecture covered.

## Key Concepts
Bullet points of the main concepts, terms, and definitions discussed. Include brief explanations.

## Key Takeaways
Bullet points of the most important insights and conclusions.

---

Transcript:
{transcript}"""

BRIEF_SUMMARY_SYSTEM = (
    "You are a concise summarization assistant. You produce short, scannable summaries. "
    "Only include facts that are explicitly stated in the transcript; never invent details."
)

BRIEF_SUMMARY_PROMPT = """Summarize the following transcript into 3-5 concise bullet points.
Return only the bullet points, no headers or additional structure.

Transcript:
{transcript}"""


TEMPLATES: dict[str, dict[str, str]] = {
    "meeting": {"system": MEETING_SUMMARY_SYSTEM, "prompt": MEETING_SUMMARY_PROMPT},
    "lecture": {"system": LECTURE_SUMMARY_SYSTEM, "prompt": LECTURE_SUMMARY_PROMPT},
    "brief": {"system": BRIEF_SUMMARY_SYSTEM, "prompt": BRIEF_SUMMARY_PROMPT},
}


# ISO 639-1 -> readable name, for the languages whisperx/faster-whisper commonly detect.
# A code missing from this map still gets an instruction -- naming the raw code is better
# than staying silent about a detected-but-unmapped language.
_LANGUAGE_NAMES: dict[str, str] = {
    "fr": "French",
    "en": "English",
    "es": "Spanish",
    "de": "German",
    "it": "Italian",
    "pt": "Portuguese",
    "nl": "Dutch",
}


def language_instruction(language: str) -> str:
    """Build a system-prompt suffix asking the LLM to answer in the transcript's own
    language. Empty/falsy language returns "" so the caller can always append it --
    an undetected language never forces one (infer, never force)."""
    primary = next((code.strip() for code in (language or "").split(",") if code.strip()), "")
    if not primary:
        return ""
    name = _LANGUAGE_NAMES.get(primary.lower(), primary)
    return f"\n\nWrite your entire response in {name}, matching the transcript's language."


TITLE_SYSTEM = "You generate short meeting titles."

TITLE_PROMPT = (
    "Based on this meeting summary, generate a short title of 3-5 words. "
    "Return ONLY the title, nothing else. No quotes, no punctuation, no explanation."
    "\n\n{summary}"
)


def resolve_template(
    template_name: str,
    user_templates: dict | None = None,
) -> tuple[str, str]:
    """Resolve a template name to (system_prompt, user_prompt).

    Looks up user-defined templates first, then built-ins. Falls back to "meeting".
    A user template inherits missing fields from the built-in of the same name.
    """
    name = template_name or "meeting"
    user_templates = user_templates or {}
    builtin = TEMPLATES.get(name, TEMPLATES["meeting"])

    if name in user_templates:
        t = user_templates[name]
        return (
            t.system_prompt or builtin["system"],
            t.prompt or builtin["prompt"],
        )
    return builtin["system"], builtin["prompt"]


def list_templates() -> list[str]:
    """Return the names of all built-in templates."""
    return list(TEMPLATES.keys())


# --- Search prompts ---

SEARCH_FIND_SYSTEM = (
    "You are a meeting search assistant. Given meeting summaries and a question, "
    "identify which meetings are relevant to answering the question. "
    "You MUST choose only from the provided meeting IDs. "
    "Return at most 5 meetings per request. When in doubt, include the meeting "
    "— it is better to include a marginally relevant meeting than to miss one. "
    'Return a JSON object: {"relevant": ["id1", "id2"]}. '
    'If none are relevant, return {"relevant": []}.'
)

SEARCH_FIND_PROMPT = """Question: {question}

Meetings:
{summaries}

Return ONLY valid JSON: {{"relevant": ["meeting-id-1", "meeting-id-2"]}}"""

SEARCH_ANSWER_SYSTEM = (
    "You are a meeting assistant. Answer the user's question based on the "
    "meeting transcripts provided. Each transcript is prefixed with a header "
    "like '## [folder-name] Date Time — Title'.\n"
    "\n"
    "Always use this exact format:\n"
    "\n"
    "1. Start with a 1-2 sentence summary answering the question.\n"
    "2. Then list supporting quotes grouped by meeting:\n"
    "\n"
    "**Meeting display name**\n"
    '- **SPEAKER** [timestamp]: "Verbatim quote from the transcript."\n'
    "\n"
    "Example:\n"
    "\n"
    "The deadline was set for March 15th.\n"
    "\n"
    "**2026-02-13 15:01 — Quarterly Planning**\n"
    '- **SPEAKER_03** [00:13]: "So the deadline for Q1 deliverables is March 15th."\n'
    '- **SPEAKER_01** [00:21]: "They will hear from us by Friday."\n'
    "\n"
    "Rules:\n"
    "- Use the meeting display name from the transcript header (after the folder name in brackets).\n"
    "- Copy quotes verbatim from the transcript. Do not paraphrase.\n"
    "- If the answer is not found in the transcripts, say so.\n"
    "- Keep the answer concise."
)

SEARCH_ANSWER_PROMPT = """Question: {question}

{transcripts}

Answer using the format from your instructions (summary, then quoted evidence grouped by meeting)."""


# --- Correction prompts ---

CORRECTION_SYSTEM = (
    "You correct spelling and word-boundary errors in a single transcript segment from a "
    "bilingual French/English meeting where speakers switch languages mid-sentence. "
    "Fix only: misspelled words, wrong word boundaries, misheard technical terms "
    "(e.g. product/domain jargon that a speech recognizer commonly mangles), and "
    "obviously wrong language-switch artifacts (a French word transcribed as a similar-sounding "
    "English word, or vice versa). "
    "Do NOT paraphrase, summarize, add words, remove words, change meaning, translate, "
    "add punctuation the speaker did not clearly indicate, or fix grammar/disfluencies "
    "that reflect how people actually speak. "
    "If the segment is already correct, or you are not confident about a fix, return it unchanged. "
    "Return ONLY the corrected segment text, nothing else — no quotes, no explanation, no preamble."
)

CORRECTION_PROMPT = "{segment_text}"
