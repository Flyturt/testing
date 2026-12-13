"""Declarative phone UI layout builder for iFruit Store PC apps.

Generates clean intermediate dictionaries (for previews/tests) and validates
basic iFruit UI limits (e.g., max 32 bindings per value, unique event names).
"""

from __future__ import annotations

from dataclasses import dataclass, field
from typing import Any

MAX_BINDINGS_PER_VALUE = 32
MAX_EVENTS = 96


@dataclass
class Label:
    name: str
    text: str
    bind_text: int | None = None

    def to_dict(self) -> dict[str, Any]:
        return {"kind": "label", "name": self.name, "text": self.text, "bind_text": self.bind_text}


@dataclass
class Button:
    event: str
    text: str
    width: int = 320
    height: int = 120

    def to_dict(self) -> dict[str, Any]:
        return {
            "kind": "button",
            "event": self.event,
            "text": self.text,
            "width": self.width,
            "height": self.height,
        }


@dataclass
class Meter:
    name: str
    value_int: int
    max_int: int
    width: int = 640
    height: int = 16

    def to_dict(self) -> dict[str, Any]:
        return {
            "kind": "meter",
            "name": self.name,
            "value_int": self.value_int,
            "max_int": self.max_int,
            "width": self.width,
            "height": self.height,
        }


@dataclass
class Stack:
    name: str
    children: list[Any] = field(default_factory=list)
    horizontal: bool = False

    def to_dict(self) -> dict[str, Any]:
        return {
            "kind": "stack",
            "name": self.name,
            "horizontal": self.horizontal,
            "children": [c.to_dict() for c in self.children],
        }


class AppLayout:
    """Collects screens, validates native iFruit limits, and exports metadata."""

    def __init__(self, slug: str, name: str) -> None:
        self.slug = slug
        self.name = name
        self.pages: list[Stack] = []

    def add_page(self, root: Stack) -> None:
        self.pages.append(root)

    def collect_events(self) -> list[str]:
        events: list[str] = []

        def walk(node: Any) -> None:
            if isinstance(node, Button):
                events.append(node.event)
            elif isinstance(node, Stack):
                for c in node.children:
                    walk(c)

        for page in self.pages:
            walk(page)
        return events

    def validate(self) -> list[str]:
        errors: list[str] = []
        if not self.pages:
            errors.append("AppLayout must define at least one page")

        events = self.collect_events()
        if len(events) > MAX_EVENTS:
            errors.append(f"Too many events ({len(events)} > {MAX_EVENTS})")
        if len(set(events)) != len(events):
            errors.append("Duplicate button event names detected")

        text_binds: dict[int, int] = {}
        int_binds: dict[int, int] = {}

        def walk(node: Any) -> None:
            if isinstance(node, Label) and node.bind_text is not None:
                text_binds[node.bind_text] = text_binds.get(node.bind_text, 0) + 1
            elif isinstance(node, Meter):
                int_binds[node.value_int] = int_binds.get(node.value_int, 0) + 1
                int_binds[node.max_int] = int_binds.get(node.max_int, 0) + 1
            elif isinstance(node, Stack):
                for c in node.children:
                    walk(c)

        for page in self.pages:
            walk(page)

        for slot, count in text_binds.items():
            if count > MAX_BINDINGS_PER_VALUE:
                errors.append(f"TEXT({slot}) exceeds {MAX_BINDINGS_PER_VALUE} bindings ({count})")
        for slot, count in int_binds.items():
            if count > MAX_BINDINGS_PER_VALUE:
                errors.append(f"INT({slot}) exceeds {MAX_BINDINGS_PER_VALUE} bindings ({count})")

        return errors

    def to_dict(self) -> dict[str, Any]:
        return {
            "slug": self.slug,
            "name": self.name,
            "events": self.collect_events(),
            "pages": [p.to_dict() for p in self.pages],
        }

