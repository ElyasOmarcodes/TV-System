"""The tests run beside a training: they must not take its GPU or TPU."""

import os

os.environ.setdefault("JAX_PLATFORMS", "cpu")
