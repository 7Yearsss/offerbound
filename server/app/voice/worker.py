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

from livekit.agents import Agent, AgentServer, AgentSession, JobContext, JobProcess, StopResponse, cli, inference, llm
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


class InterviewerAgent(Agent):
    def __init__(self, script: InterviewScript, ctx: JobContext) -> None:
        super().__init__(instructions="You are a calm, experienced interviewer.")
        self.script = script
        self.ctx = ctx

    async def on_enter(self) -> None:
        await self.play(self.script.opening())

    async def on_user_turn_completed(self, turn_ctx: llm.ChatContext, new_message: llm.ChatMessage) -> None:
        await self.play(await self.script.answered(new_message.text_content or ""))
        raise StopResponse()  # The script speaks; there is no free-form reply.

    async def play(self, steps: list[Step]) -> None:
        for step in steps:
            if isinstance(step, Tell):
                try:
                    payload = json.dumps(step.data, ensure_ascii=False)
                    await self.ctx.room.local_participant.send_text(payload, topic=TOPIC)
                except Exception:  # No app in the room (console, debugger): the spoken interview goes on.
                    log.debug("Could not send %s to the app", step.data, exc_info=True)
            elif isinstance(step, Say):
                self.session.say(step.text, allow_interruptions=False)
        if self.script.finished:
            asyncio.get_running_loop().call_later(8, self.ctx.shutdown, "interview finished")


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
        tts=elevenlabs.TTS(voice_id=config.voice_id, model="eleven_flash_v2_5"),
        vad=ctx.proc.userdata["vad"],
        turn_detection=inference.TurnDetector(),
        min_endpointing_delay=0.8,
        max_endpointing_delay=4.0,
    )
    await session.start(agent=InterviewerAgent(script, ctx), room=ctx.room)


if __name__ == "__main__":
    cli.run_app(server)
