"""The interviewer process: joins each room the app opens, listens, and runs `InterviewScript`.

Needs the `voice` extra. Run with `python -m app.voice.worker start` (`dev` locally), with LIVEKIT_URL,
LIVEKIT_API_KEY, LIVEKIT_API_SECRET, ELEVEN_API_KEY and the server's DATABASE_URL and AI gateway settings.
Speech-to-text and the voice are ElevenLabs; the questions, follow-ups and rubric are ours (docs/12 §4.8).
"""

import asyncio
import json
import logging
import time
import uuid
from collections.abc import AsyncIterator
from typing import Any

from livekit.agents import (
    Agent,
    AgentServer,
    AgentSession,
    FlushSentinel,
    JobContext,
    JobProcess,
    ModelSettings,
    TurnHandlingOptions,
    cli,
    inference,
    llm,
)
from livekit.plugins import elevenlabs, silero

from app import db
from app.account import store
from app.ai import AiError, ChatModel, Gateway
from app.catalog import questions
from app.catalog.questions import GradingSpec
from app.mock.interviewer import Interviewer
from app.settings import Settings
from app.voice.routes import AGENT_NAME, TOPIC
from app.voice.script import InterviewScript, Say, Step, Tell

log = logging.getLogger(__name__)
FOLLOW_UP_TIMEOUT = 4.0
# Without dispatch metadata (`console`, `lk agent debugger`) the interview runs these bank questions, unmetered.
DEBUG_SLOTS = [
    {"pointId": "beh-tell-me-about-yourself", "questionId": "q1"},
    {"pointId": "sd-rate-limiter", "questionId": "q1"},
]


def prewarm(proc: JobProcess) -> None:
    proc.userdata["vad"] = silero.VAD.load()


server = AgentServer(setup_fnc=prewarm)


def follow_ups(chat: ChatModel, config: Settings, device_id: uuid.UUID | None):
    interviewer = Interviewer(chat)

    async def ask(spec: GradingSpec, answer: str) -> str | None:
        if device_id is not None and not await store.consume_turn(device_id, config.mock_turns_per_day):
            return None
        started = time.monotonic()
        try:
            result = await asyncio.wait_for(interviewer.follow_up(spec, answer), FOLLOW_UP_TIMEOUT)
        except (AiError, TimeoutError) as error:
            log.warning("Voice follow-up for %s/%s failed: %s", spec.point_id, spec.question_id, error)
            return None
        finally:
            log.info("follow-up decision took %.0f ms", (time.monotonic() - started) * 1000)
        return result.follow_up

    return ask


class ScriptedModel(llm.LLM):
    """Fills the session's model slot so every user turn, spoken or typed, goes through `llm_node`, which answers
    from the script. Nothing calls `chat`."""

    def chat(self, **_: Any) -> llm.LLMStream:  # pyright: ignore[reportIncompatibleMethodOverride]
        raise NotImplementedError("the interviewer's lines come from InterviewScript")


class InterviewerAgent(Agent):
    def __init__(self, script: InterviewScript, ctx: JobContext) -> None:
        super().__init__(instructions="You are a calm, experienced interviewer.", allow_interruptions=False)
        self.script = script
        self.ctx = ctx

    async def on_enter(self) -> None:
        for text in await self.perform(self.script.opening()):
            self.session.say(text, allow_interruptions=False)

    async def llm_node(
        self, chat_ctx: llm.ChatContext, tools: list[llm.Tool], model_settings: ModelSettings
    ) -> AsyncIterator[str | FlushSentinel]:
        answer = next(
            (
                item.text_content or ""
                for item in reversed(chat_ctx.items)
                if item.type == "message" and item.role == "user"
            ),
            "",
        )
        # The acknowledgement goes to speech now; the model's decision (about a second) is heard after it.
        if ack := self.script.acknowledgement(answer):
            yield ack + " "
            yield FlushSentinel()
        for text in await self.perform(await self.script.answered(answer, acknowledged=ack is not None)):
            yield text + " "

    async def perform(self, steps: list[Step]) -> list[str]:
        """Sends the app its events and returns the lines to speak."""
        lines: list[str] = []
        for step in steps:
            if isinstance(step, Tell):
                try:
                    payload = json.dumps(step.data, ensure_ascii=False)
                    await self.ctx.room.local_participant.send_text(payload, topic=TOPIC)
                except Exception:  # No app in the room (console, debugger): the spoken interview goes on.
                    log.debug("Could not send %s to the app", step.data, exc_info=True)
            elif isinstance(step, Say):
                lines.append(step.text)
        if self.script.finished:
            asyncio.get_running_loop().call_later(8, self.ctx.shutdown, "interview finished")
        return lines


@server.rtc_session(agent_name=AGENT_NAME)
async def interview(ctx: JobContext) -> None:
    config = Settings()
    db.init_engine(config.database_url)
    ctx.add_shutdown_callback(db.dispose)
    metadata = json.loads(ctx.job.metadata or "{}")
    device_id = uuid.UUID(metadata["deviceId"]) if "deviceId" in metadata else None
    specs = [
        spec
        for slot in metadata.get("slots", DEBUG_SLOTS)
        if (spec := await questions.grading_spec(slot["pointId"], slot["questionId"], device_id)) is not None
    ]
    script = InterviewScript(specs, follow_ups(Gateway(config), config, device_id))

    await ctx.connect()
    session = AgentSession(
        stt=elevenlabs.STT(),
        llm=ScriptedModel(),
        tts=elevenlabs.TTS(voice_id=config.voice_id, model="eleven_flash_v2_5"),
        vad=ctx.proc.userdata["vad"],
        # Dynamic endpointing learns this candidate's pauses within 0.5-3 s; the turn detector keeps a thinking pause
        # mid-answer from ending the turn. No preemptive generation: llm_node advances the script.
        turn_handling=TurnHandlingOptions(
            turn_detection=inference.TurnDetector(),
            endpointing={"mode": "dynamic", "min_delay": 0.5, "max_delay": 3.0},
        ),
    )
    await session.start(agent=InterviewerAgent(script, ctx), room=ctx.room)


if __name__ == "__main__":
    cli.run_app(server)
