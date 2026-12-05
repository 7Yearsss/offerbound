from enum import StrEnum


class AiErrorKind(StrEnum):
    DISABLED = "disabled"  # no gateway configured, or the tier has no models
    UNAVAILABLE = "unavailable"  # every model of the tier failed
    INVALID_OUTPUT = "invalid_output"  # the model kept answering with unusable structured output


class AiError(Exception):
    def __init__(self, kind: AiErrorKind, message: str) -> None:
        super().__init__(message)
        self.kind = kind
