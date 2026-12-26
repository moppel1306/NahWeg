"""Stellt den Tests die Integration aus diesem Repository bereit."""

from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).parents[2]))
import custom_components  # noqa: E402,F401
