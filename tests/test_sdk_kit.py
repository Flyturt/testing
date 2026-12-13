"""Tests for sdk/ifruit_kit (Python RBF0 parser/serializer + layout validator)."""

from __future__ import annotations

import pathlib
import sys
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "sdk"))

from ifruit_kit import AppLayout, Attr, Button, Element, Label, Meter, RawBytes, RbfDoc, Stack  # noqa: E402


class TestSdkKit(unittest.TestCase):
    def test_rbf_roundtrip(self) -> None:
        doc = RbfDoc(
            top=1,
            children=[
                Element(
                    name="Root",
                    hdr=b"\x00\x00\x00\x00\x01\x00",
                    children=[
                        Attr(name="Visible", atype=0x20),
                        Element(
                            name="Name",
                            children=[RawBytes(b"GRD_HomeScreenContent\x00")],
                        ),
                    ],
                )
            ],
        )
        encoded = doc.serialize()
        decoded = RbfDoc.parse(encoded)
        self.assertEqual(decoded, doc)

    def test_layout_validation_and_export(self) -> None:
        app = AppLayout(slug="hello", name="Hello World")
        app.add_page(
            Stack(
                name="STACK_Hello",
                children=[
                    Label("TXT_Title", "Hello, world!"),
                    Label("TXT_Uptime", "", bind_text=0),
                    Meter("METER_Taps", value_int=0, max_int=1),
                    Button("HELLO_TAP", "Tap me"),
                ],
            )
        )
        self.assertEqual(app.validate(), [])
        data = app.to_dict()
        self.assertEqual(data["events"], ["HELLO_TAP"])

    def test_layout_rejects_duplicate_events(self) -> None:
        app = AppLayout(slug="dup", name="Dup")
        app.add_page(
            Stack(
                name="STACK_Dup",
                children=[Button("SAME_EV", "A"), Button("SAME_EV", "B")],
            )
        )
        errors = app.validate()
        self.assertTrue(any("Duplicate" in e for e in errors))


if __name__ == "__main__":
    unittest.main()

