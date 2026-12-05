"""The "task" interview mode, an experiment beside the scripted one: the interview is a LiveKit TaskGroup with one
AgentTask per question. The model runs each question as a conversation (answers, follow-ups, questions back,
repeats) and calls `finish_question` when it is done; the code reads every question out word for word, keeps the
order, and ends a question the model won't (`Budget`). docs.livekit.io/agents/logic/tasks/."""

import asyncio
import json
import logging
import time
import uuid
from collections.abc import AsyncIterator, Awaitable, Callable
from dataclasses import dataclass
from typing import Any, Literal

from livekit.agents import Agent, AgentTask, FlushSentinel, JobContext, ModelSettings, function_tool, llm
from livekit.agents.beta.workflows import TaskCompletedEvent, TaskGroup
from livekit.plugins import openai

from app.account import store
from app.catalog.questions import GradingSpec
from app.mock.lines import Lines
from app.settings import Settings
from app.voice.budget import WRAP_UP, Budget, Pace, SpeechGuard, instructions
from app.voice.routes import TOPIC

log = logging.getLogger(__name__)


def model(config: Settings) -> llm.LLM:
    """The realtime provider (Groq), falling back to the gateway's fast model."""
    models: list[llm.LLM] = []
    if config.realtime_gateway_key:
        for name in config.ai_models_realtime:
            models.append(
                openai.LLM(
                    model=name,
                    base_url=config.realtime_gateway_url,
                    api_key=config.realtime_gateway_key,
                    temperature=0.4,
                    reasoning_effort=config.realtime_reasoning_effort or "low",  # pyright: ignore[reportArgumentType]
                )
            )
    if config.ai_gateway_url and config.ai_gateway_key:
        base = config.ai_gateway_url.rstrip("/")
        base = base if base.endswith("/v1") else f"{base}/v1"
        for name in config.ai_models_fast[:1]:
            models.append(openai.LLM(model=name, base_url=base, api_key=config.ai_gateway_key, temperature=0.4))
    if not models:
        raise RuntimeError("the task interview needs a model")
    return models[0] if len(models) == 1 else llm.FallbackAdapter(models)


@dataclass(frozen=True, slots=True)
class QuestionResult:
    index: int
    answer: str
    outcome: Literal["answered", "passed", "stopped", "limit"]


class OutOfTurns(Exception):
    """The device used up its interviewer turns for the day."""


class QuestionTask(AgentTask[QuestionResult]):
    def __init__(
        self, index: int, spec: GradingSpec, opening: str, budget: Budget, may_ask: Callable[[], Awaitable[bool]]
    ) -> None:
        super().__init__(instructions=instructions(spec))
        self.index = index
        self.spec = spec
        self.opening = opening
        # Shared by every visit to this question, so going back neither loses what was said nor resets the bounds.
        self.budget = budget
        self.may_ask = may_ask

    async def on_enter(self) -> None:
        # Said by the code, not the model: a new question is read out exactly as the bank has it.
        self.session.say(self.opening)

    async def llm_node(
        self, chat_ctx: llm.ChatContext, tools: list[llm.Tool], model_settings: ModelSettings
    ) -> AsyncIterator[llm.ChatChunk | str | FlushSentinel]:
        """The model's turn. The bounds are applied here rather than in `on_user_turn_completed`, which typed turns
        skip. What the model says goes through `SpeechGuard` before it is spoken; tool calls pass straight through."""
        if self.done():
            return
        last = chat_ctx.items[-1] if chat_ctx.items else None
        # A step after a tool call is the same turn: the candidate's words are counted once.
        if last is not None and last.type == "message" and last.role == "user":
            pace = self.budget.heard(last.text_content or "", time.monotonic())
            log.info("Question %d, turn %d: %s", self.index, len(self.budget.turns), pace)
            if not await self.may_ask():
                self._finish("limit")
                return
            if pace is Pace.STOP:
                self._finish("stopped")
                return
            if pace is Pace.WRAP:
                chat_ctx = chat_ctx.copy()
                chat_ctx.add_message(role="system", content=WRAP_UP)
        guard = SpeechGuard()
        finishing = False
        async for chunk in Agent.default.llm_node(self, chat_ctx, tools, model_settings):
            if not isinstance(chunk, llm.ChatChunk) or chunk.delta is None:
                if isinstance(chunk, str):
                    for sentence in guard.feed(chunk):
                        yield sentence + " "
                else:
                    yield chunk
                continue
            for sentence in guard.feed(chunk.delta.content or ""):
                yield sentence + " "
            if chunk.delta.tool_calls:
                finishing = finishing or any(c.name == "finish_question" for c in chunk.delta.tool_calls)
                yield llm.ChatChunk(
                    id=chunk.id, delta=llm.ChoiceDelta(role="assistant", tool_calls=chunk.delta.tool_calls)
                )
            elif chunk.usage is not None:
                yield llm.ChatChunk(id=chunk.id, usage=chunk.usage)
        for sentence in guard.end(finishing):
            yield sentence + " "

    @function_tool
    async def finish_question(self, outcome: Literal["answered", "passed"]) -> None:
        """Call when this question is done: "answered" when the answer covers it well enough or you've asked your
        follow-ups, "passed" when the candidate doesn't know or wants to skip. Say nothing after calling it."""
        self._finish(outcome)

    def _finish(self, outcome: Literal["answered", "passed", "stopped", "limit"]) -> None:
        if not self.done():
            log.info("Question %d finished: %s", self.index, outcome)
            self.complete(QuestionResult(self.index, self.budget.answer, outcome))


class TaskInterviewer(Agent):
    def __init__(
        self, specs: list[GradingSpec], lines: Lines, ctx: JobContext, config: Settings, device_id: uuid.UUID | None
    ) -> None:
        super().__init__(instructions="You are a calm, experienced interviewer.")
        self.specs = specs
        self.lines = lines
        self.ctx = ctx
        self.config = config
        self.device_id = device_id
        self.budgets: dict[int, Budget] = {}
        self.finished = False

    async def llm_node(
        self, chat_ctx: llm.ChatContext, tools: list[llm.Tool], model_settings: ModelSettings
    ) -> AsyncIterator[str]:
        # Between and after the questions there is nothing for the model to say.
        return
        yield

    async def on_enter(self) -> None:
        self.session.say(self.lines.opening)
        group = TaskGroup(summarize_chat_ctx=False, on_task_completed=self._completed)
        for index, spec in enumerate(self.specs):
            group.add(
                lambda index=index, spec=spec: self._question(index, spec),
                id=f"question_{index + 1}",
                description=f"Question {index + 1}: {spec.prompt}",
            )
        try:
            await group
        except OutOfTurns:
            log.info("Interview ended: out of turns")
        self.finished = True
        self.session.say(self.lines.closing)
        await self._tell({"type": "done", "text": self.lines.closing})
        asyncio.get_running_loop().call_later(8, self.ctx.shutdown, "interview finished")

    def _question(self, index: int, spec: GradingSpec) -> QuestionTask:
        if index not in self.budgets:
            opening = spec.prompt if index == 0 else f"{self.lines.transition(index)} {spec.prompt}"
            self.budgets[index] = Budget(time.monotonic())
            event = {"type": "question", "index": index, "pointId": spec.point_id, "questionId": spec.question_id}
            asyncio.get_running_loop().create_task(self._tell(event))
        elif index < max(self.budgets):
            opening = "Sure, go ahead."  # The candidate asked to go back to this one.
        else:
            opening = "Okay, back to where we were."
        return QuestionTask(index, spec, opening, self.budgets[index], self._may_ask)

    async def _completed(self, event: TaskCompletedEvent) -> None:
        result: QuestionResult = event.result
        await self._tell({"type": "answer", "index": result.index, "text": result.answer, "followUp": False})
        if result.outcome == "limit":
            raise OutOfTurns

    async def _may_ask(self) -> bool:
        return self.device_id is None or await store.consume_turn(self.device_id, self.config.mock_turns_per_day)

    async def _tell(self, data: dict[str, Any]) -> None:
        try:
            await self.ctx.room.local_participant.send_text(json.dumps(data, ensure_ascii=False), topic=TOPIC)
        except Exception:  # No app in the room (console, debugger): the spoken interview goes on.
            log.debug("Could not send %s to the app", data, exc_info=True)
