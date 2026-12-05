"""The interviewer process: joins each room the app opens, listens, and runs `InterviewScript`.

Needs the `voice` extra. Run with `python -m app.voice.worker start` (`dev` locally), with LIVEKIT_URL,
LIVEKIT_API_KEY, LIVEKIT_API_SECRET, ELEVEN_API_KEY and the server's DATABASE_URL and AI gateway settings.
Speech-to-text and the voice are ElevenLabs; the questions, follow-ups and rubric are ours (docs/12 §4.8).
"""

import asyncio
import json
import logging
import re
import time
import uuid
from collections.abc import AsyncIterator
from dataclasses import dataclass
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
    UserInputTranscribedEvent,
    UserStateChangedEvent,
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
from app.mock.lines import FALLBACK, Lines, interview_lines
from app.settings import Settings
from app.voice import tasked
from app.voice.routes import AGENT_NAME, TOPIC
from app.voice.script import Decision, InterviewScript, Say, Step, Tell

log = logging.getLogger(__name__)
FOLLOW_UP_TIMEOUT = 4.0
LINES_TIMEOUT = 6.0
# An answer this long is worth deciding on before the turn is over; shorter ones are still being started.
SPECULATE_FROM_WORDS = 8
# Without dispatch metadata (`console`, `lk agent debugger`) the interview runs these bank questions, unmetered.
DEBUG_SLOTS = [
    {"pointId": "beh-tell-me-about-yourself", "questionId": "q1"},
    {"pointId": "sd-rate-limiter", "questionId": "q1"},
]


def prewarm(proc: JobProcess) -> None:
    proc.userdata["vad"] = silero.VAD.load()


server = AgentServer(setup_fnc=prewarm)


def _key(index: int, asked: str | None, answer: str) -> tuple[int, str, str]:
    return index, asked or "", " ".join(re.sub(r"[^\w]+", " ", answer.lower()).split())


@dataclass
class Pending:
    key: tuple[int, str, str]
    reaction: asyncio.Future[str | None]
    decision: asyncio.Task[Decision | None]


class Decider:
    """Gets the model's decision on an answer. It can start early, from the transcript so far, so the model runs
    during the pause in which the turn detector decides the candidate is done; if the final answer matches, that
    run is used. Nothing here changes the interview, so an early run that goes unused is only a wasted call."""

    def __init__(self, interviewer: Interviewer) -> None:
        self._interviewer = interviewer
        self._pending: Pending | None = None

    def decide(self, index: int, spec: GradingSpec, answer: str, asked: str | None = None) -> Pending:
        key = _key(index, asked, answer)
        if self._pending is not None and self._pending.key == key:
            log.debug("Decision for %r already running", key[2][:40])
            return self._pending
        if self._pending is not None:
            self._pending.decision.cancel()
        loop = asyncio.get_running_loop()
        reaction: asyncio.Future[str | None] = loop.create_future()

        def heard(text: str) -> None:
            if not reaction.done():
                reaction.set_result(text)

        async def run() -> Decision | None:
            started = time.monotonic()
            try:
                result = await asyncio.wait_for(
                    self._interviewer.follow_up_streaming(spec, answer, heard, asked), FOLLOW_UP_TIMEOUT
                )
                log.info("Candidate intent: %s", result.intent)
                return Decision(result.reaction, result.follow_up, result.intent)
            except (AiError, TimeoutError) as error:
                log.warning("Follow-up for %s/%s failed: %s", spec.point_id, spec.question_id, error)
                return None
            finally:
                if not reaction.done():
                    reaction.set_result(None)
                log.info("follow-up decision took %.0f ms", (time.monotonic() - started) * 1000)

        self._pending = Pending(key, reaction, asyncio.create_task(run()))
        return self._pending


class ScriptedModel(llm.LLM):
    """Fills the session's model slot so every user turn, spoken or typed, goes through `llm_node`, which answers
    from the script. Nothing calls `chat`."""

    def chat(self, **_: Any) -> llm.LLMStream:  # pyright: ignore[reportIncompatibleMethodOverride]
        raise NotImplementedError("the interviewer's lines come from InterviewScript")


class InterviewerAgent(Agent):
    def __init__(
        self, script: InterviewScript, decider: Decider, ctx: JobContext, config: Settings, device_id: uuid.UUID | None
    ) -> None:
        super().__init__(instructions="You are a calm, experienced interviewer.")
        self.script = script
        self.decider = decider
        self.ctx = ctx
        self.config = config
        self.device_id = device_id
        self.heard: list[str] = []
        self.interim = ""
        # What the candidate said in a turn whose reply they cut off before the script took it in: it belongs to
        # their next turn.
        self.carry = ""

    async def on_enter(self) -> None:
        self.session.on("user_input_transcribed", self._transcribed)
        self.session.on("user_state_changed", self._stopped_speaking)
        for text in await self.perform(self.script.opening()):
            self.session.say(text)

    def _transcribed(self, event: UserInputTranscribedEvent) -> None:
        if not event.is_final:
            self.interim = event.transcript
            return
        self.heard.append(event.transcript)
        self.interim = ""
        self._speculate()

    def _stopped_speaking(self, event: UserStateChangedEvent) -> None:
        # The candidate went quiet: the turn detector is now deciding whether they're done, which is the time to
        # get the model going on what was said.
        if event.old_state == "speaking" and event.new_state == "listening":
            self._speculate()

    def _speculate(self) -> None:
        so_far = " ".join([self.carry, *self.heard, self.interim]).strip()
        if self.script.needs_decision(so_far) and len(so_far.split()) >= SPECULATE_FROM_WORDS:
            self.decider.decide(self.script.index, self.script.spec, so_far, self.script.follow_up)

    async def llm_node(
        self, chat_ctx: llm.ChatContext, tools: list[llm.Tool], model_settings: ModelSettings
    ) -> AsyncIterator[str | FlushSentinel]:
        said = next(
            (
                item.text_content or ""
                for item in reversed(chat_ctx.items)
                if item.type == "message" and item.role == "user"
            ),
            "",
        )
        answer = self.carry = " ".join(filter(None, [self.carry, said.strip()]))
        self.heard.clear()
        self.interim = ""
        decision: Decision | None = None
        if self.script.needs_decision(answer) and await self._may_ask():
            turn_ended = time.monotonic()
            pending = self.decider.decide(self.script.index, self.script.spec, answer, self.script.follow_up)
            # The reaction is spoken the moment the model has written it; the follow-up, if any, comes after it.
            if reaction := await asyncio.shield(pending.reaction):
                yield reaction + " "
                yield FlushSentinel()
            decision = await asyncio.shield(pending.decision)
            log.info("decision ready %.0f ms after the turn ended", (time.monotonic() - turn_ended) * 1000)
            if decision is None:
                log.warning("Fallback: no reaction or follow-up for question %d", self.script.index)
        self.carry = ""
        for text in await self.perform(self.script.answered(answer, decision)):
            yield text + " "

    async def _may_ask(self) -> bool:
        return self.device_id is None or await store.consume_turn(self.device_id, self.config.mock_turns_per_day)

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


async def _lines(chat: ChatModel, specs: list[GradingSpec]) -> Lines:
    try:
        return await asyncio.wait_for(interview_lines(chat, specs), LINES_TIMEOUT)
    except (AiError, TimeoutError) as error:
        log.warning("Fallback: fixed interview lines (%s)", error)
        return FALLBACK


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
    gateway = Gateway(config)
    # The interviewer's own lines are written while the room connects.
    lines = asyncio.create_task(_lines(gateway, specs))
    await ctx.connect()
    mode = metadata.get("mode", config.interview_mode)
    log.info("Interview mode: %s", mode)

    session = AgentSession(
        stt=elevenlabs.STT(),
        llm=tasked.model(config) if mode == "task" else ScriptedModel(),
        tts=elevenlabs.TTS(voice_id=config.voice_id, model="eleven_flash_v2_5"),
        vad=ctx.proc.userdata["vad"],
        # Dynamic endpointing learns this candidate's pauses within 0.8-3 s; the turn detector keeps a thinking pause
        # mid-answer from ending the turn, and the floor gives the speech-to-text time to finish the last words.
        # LiveKit's preemptive generation stays off: llm_node advances the script, and the Decider starts the model
        # early instead. The candidate can cut the interviewer off at any time, as in a real call; a cough or an
        # "mm-hm" that turns out not to be a turn lets it carry on.
        turn_handling=TurnHandlingOptions(
            turn_detection=inference.TurnDetector(),
            endpointing={"mode": "dynamic", "min_delay": 0.8, "max_delay": 3.0},
            # Adaptive: LiveKit's barge-in model tells a real interruption from an "mm-hm". It is only on by default
            # when the agent is deployed to LiveKit Cloud, and this worker is self-hosted
            # (docs.livekit.io/agents/logic/turns/adaptive-interruption-handling).
            interruption={"enabled": True, "mode": "adaptive", "resume_false_interruption": True},
        ),
    )
    if mode == "task":
        agent: Agent = tasked.TaskInterviewer(specs, await lines, ctx, config, device_id)
    else:
        agent = InterviewerAgent(
            InterviewScript(specs, await lines), Decider(Interviewer(gateway)), ctx, config, device_id
        )
    await session.start(agent=agent, room=ctx.room)


if __name__ == "__main__":
    cli.run_app(server)
