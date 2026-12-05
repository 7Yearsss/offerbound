"""Real-time voice interviews over LiveKit (docs/12-ai-integration.md §4.8).

`routes` hands the app a short-lived room token and dispatches the interviewer; `worker` is the interviewer process
(the `voice` extra); `script` is the interview itself, free of LiveKit so it can be tested on its own.
"""
