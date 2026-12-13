"""Minimal pure-Python RBF0 binary tree reader and writer.

Matches the grammar implemented in `host/src/rbf.rs`. Contains no game bytes.
"""

from __future__ import annotations

from dataclasses import dataclass, field
import struct
from typing import Union

RBF0_MAGIC = b"RBF0"
MAX_NAMES = 0xFB


@dataclass
class Element:
    name: str
    hdr: bytes = b"\x00" * 6
    children: list["Node"] = field(default_factory=list)


@dataclass
class Attr:
    name: str
    atype: int
    raw: bytes = b""


@dataclass
class RawBytes:
    data: bytes


Node = Union[Element, Attr, RawBytes]


@dataclass
class RbfDoc:
    top: int | None = 1
    children: list[Node] = field(default_factory=list)

    @classmethod
    def parse(cls, data: bytes) -> "RbfDoc":
        if len(data) < 4 or data[:4] != RBF0_MAGIC:
            raise ValueError("Not an RBF0 buffer")

        names: list[str] = []
        stack: list[list[Node]] = [[]]
        headers: list[tuple[str, bytes]] = []
        top: int | None = None
        p = 4

        while p < len(data):
            if p + 2 > len(data):
                raise ValueError("Truncated RBF0 record header")
            idx, ty = data[p], data[p + 1]
            p += 2

            if idx == 0xFF and ty == 0xFF:
                if not headers:
                    raise ValueError("Unbalanced RBF0 close marker")
                children = stack.pop()
                name, hdr = headers.pop()
                stack[-1].append(Element(name=name, hdr=hdr, children=children))
                continue

            if idx == 0xFD and ty == 0xFF:
                (blen,) = struct.unpack_from("<I", data, p)
                p += 4
                if p + blen > len(data):
                    raise ValueError("Truncated RBF0 raw byte block")
                stack[-1].append(RawBytes(data=data[p : p + blen]))
                p += blen
                continue

            if idx == 0xFB and ty == 0xFF:
                (top,) = struct.unpack_from("<H", data, p)
                p += 2
                continue

            if idx == len(names):
                if len(names) >= MAX_NAMES:
                    raise ValueError("Too many RBF0 names")
                (nlen,) = struct.unpack_from("<H", data, p)
                p += 2
                if p + nlen > len(data):
                    raise ValueError("Truncated RBF0 name")
                name = data[p : p + nlen].decode("utf-8", errors="replace")
                p += nlen
                names.append(name)
            elif idx < len(names):
                name = names[idx]
            else:
                raise ValueError(f"Invalid RBF0 name index: {idx}")

            if ty == 0:
                if p + 6 > len(data):
                    raise ValueError("Truncated RBF0 element header")
                hdr = data[p : p + 6]
                p += 6
                headers.append((name, hdr))
                stack.append([])
            else:
                if ty == 0x60:
                    (slen,) = struct.unpack_from("<H", data, p)
                    rlen = 2 + slen
                elif ty in (0x10, 0x40):
                    rlen = 8
                elif ty == 0x50:
                    rlen = 24
                elif ty in (0x20, 0x30):
                    rlen = 0
                else:
                    raise ValueError(f"Unsupported RBF0 attribute type: {ty:#x}")
                if p + rlen > len(data):
                    raise ValueError("Truncated RBF0 attribute payload")
                stack[-1].append(Attr(name=name, atype=ty, raw=data[p : p + rlen]))
                p += rlen

        if headers or len(stack) != 1:
            raise ValueError("Unclosed RBF0 elements")

        return cls(top=top, children=stack.pop())

    def serialize(self) -> bytes:
        out = bytearray(RBF0_MAGIC)
        names: list[str] = []

        def write_ref(name: str, ty: int) -> None:
            if name in names:
                out.append(names.index(name))
                out.append(ty)
                return
            if len(names) >= MAX_NAMES:
                raise ValueError("Too many RBF0 names")
            idx = len(names)
            names.append(name)
            nb = name.encode("utf-8")
            out.append(idx)
            out.append(ty)
            out.extend(struct.pack("<H", len(nb)))
            out.extend(nb)

        def write_node(node: Node) -> None:
            if isinstance(node, Element):
                if len(node.hdr) != 6:
                    raise ValueError("Element hdr must be 6 bytes")
                write_ref(node.name, 0)
                out.extend(node.hdr)
                for child in node.children:
                    write_node(child)
                out.extend(b"\xff\xff")
            elif isinstance(node, Attr):
                write_ref(node.name, node.atype)
                out.extend(node.raw)
            elif isinstance(node, RawBytes):
                out.extend(b"\xfd\xff")
                out.extend(struct.pack("<I", len(node.data)))
                out.extend(node.data)
            else:
                raise TypeError(f"Unsupported node type: {type(node).__name__}")

        if self.top is not None:
            out.extend(b"\xfb\xff")
            out.extend(struct.pack("<H", self.top))
        for child in self.children:
            write_node(child)
        return bytes(out)

