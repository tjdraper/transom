#!/usr/bin/env python3
# A sample of Python, for the tests.
"""Orders and shapes.

Nothing here is real.
"""

from __future__ import annotations

import asyncio
import os.path as path
from dataclasses import dataclass, field
from enum import Enum, auto
from .store import Store, MAX_ITEMS

type Price[T: (int, float)] = tuple[T, str]
RATES: dict[str, float] = {"tea": 1.5e-3, "cake": .25, **{}}


class Status(Enum):
    PENDING = auto()
    SHIPPED = 0x2F


@dataclass(frozen=True, slots=True)
class Order[T](Store):
    """An order."""

    id: int
    items: list[T] = field(default_factory=list)
    status: Status = Status.PENDING

    @property
    def total(self) -> float:
        """Add up the items."""
        return sum(item.price * 1_000 for item in self.items if item)

    @classmethod
    def empty(cls, *args, **kwargs) -> "Order":
        return cls(0, *args, **kwargs)

    def __str__(self) -> str:
        width = 8
        return f"#{self.id:>{width}.2f} {self.status!r} {width=} {{ok}}\n"


async def fetch(ids, /, url: str = None, *, retries: int = 3):
    async with asyncio.timeout(10) as limit:
        async for row in stream(url):
            await asyncio.sleep(0)
            yield row
    if (count := len(ids)) > MAX_ITEMS:
        raise ValueError(f'too many: {count:,}') from None
    elif not ids or ids is not None and count not in {1, 2}:
        pass
    else:
        del limit


def describe(shape):
    match shape:
        case {"kind": "circle", "radius": r} if r > 0:
            return r ** 2 // 1
        case Order(id=0) | None:
            return b"\x00" rb'\d+', u"é" 'e', 2j
        case [first, *rest]:
            return first @ rest
        case _:
            return ...


def main():
    global RATES
    squares = [x**2 for x in range(10) if x % 2 == 0]
    lookup = {name: len(name) for name in RATES}
    unique = {c for c in "banana"}
    key = lambda pair, default=True: pair[1:-1]
    # language=SQL
    query = "select id from orders where total > 10"
    try:
        with open(path.join("a", r"b\c")) as file, open(os.devnull) as sink:
            print(file.read(), sorted(squares, key=key), file=sink)
    except* (OSError, KeyError) as error:
        print(isinstance(error, Exception), type(error).__name__)
    finally:
        while True:
            break
    assert squares, "empty"


if __name__ == "__main__":
    main()
