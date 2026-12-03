"""Python launchers for a relocatable subset of AmberTools."""

from importlib.metadata import PackageNotFoundError, version

try:
    __version__ = version("omsf-ambertools")
except PackageNotFoundError:  # Source checkout, before installation.
    __version__ = "0+unknown"

__all__ = ["__version__"]
