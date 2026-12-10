"""The household's wording for the approval card, laid over Hermes's own German catalog."""

from pathlib import Path


def register(ctx) -> None:
    ctx.register_locale("de", Path(__file__).with_name("de.yaml"))
