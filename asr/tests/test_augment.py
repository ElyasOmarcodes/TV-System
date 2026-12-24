import numpy as np
import pytest

from ghag.augment import SR, AugmentConfig, Augmenter, band, mix, _rms


def voice(seconds=2.0):
    t = np.arange(int(seconds * SR)) / SR
    env = 0.5 + 0.5 * np.sin(2 * np.pi * 3 * t)
    return env * sum(np.sin(2 * np.pi * f * t) for f in (150, 900, 2500, 5500)) * 0.1


@pytest.mark.parametrize("name", list(AugmentConfig().scenes))
def test_scene_shape_and_values(name):
    x = voice()
    y = Augmenter().scene(x, name, np.random.default_rng(0))
    assert y.shape == x.shape and np.isfinite(y).all() and _rms(y) > 1e-4


def test_mix_hits_the_requested_ratio():
    rng = np.random.default_rng(0)
    x, n = voice(), rng.normal(size=2 * SR)
    added = mix(x, n, 10) - x
    assert 20 * np.log10(_rms(x) / _rms(added)) == pytest.approx(10, abs=0.01)


def test_phone_removes_high_band():
    x = voice()
    y = Augmenter().scene(x, "phone", np.random.default_rng(1))
    before = _rms(band(x, 5000, 7900)) / _rms(x)
    after = _rms(band(y, 5000, 7900)) / _rms(y)
    assert after < before / 5


def test_call_is_reproducible_and_never_clips():
    aug = Augmenter()
    for seed in range(12):
        a = aug(voice(), np.random.default_rng(seed))
        assert np.array_equal(a, aug(voice(), np.random.default_rng(seed)))
        assert a.dtype == np.float32 and np.abs(a).max() <= 1.0


def test_empty_music_dir_is_an_error(tmp_path):
    with pytest.raises(FileNotFoundError):
        Augmenter(AugmentConfig(music_dir=str(tmp_path)))
