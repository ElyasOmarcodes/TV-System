import itertools

import numpy as np
import pytest

import tiny

jax = pytest.importorskip("jax")
jnp = jax.numpy
from ghag import jaxmodel as J  # noqa: E402

LENGTHS = np.array([16000, 24000, 9000, 24000])


def sound():
    rng, x = np.random.default_rng(0), np.zeros((4, 24000), np.int16)
    for i, n in enumerate(LENGTHS):
        x[i, :n] = (rng.normal(size=n) * 3000).clip(-32768, 32767)
    return x


def test_the_same_numbers_as_pytorch(tmp_path):
    """Scores, loss and every gradient agree with the model in transformers."""
    torch = pytest.importorskip("torch")
    pytest.importorskip("transformers", "5.27")
    from transformers import AutoModelForCTC

    folder = tiny.base(tmp_path / "base")
    model = AutoModelForCTC.from_pretrained(folder, dtype=torch.float32).train()
    p, cfg, x = J.load_params(folder), J.read_config(folder), sound()
    clips = [x[i, :n].astype(np.float32) / 32768 for i, n in enumerate(LENGTHS)]
    clips = [(c - c.mean()) / np.sqrt(c.var() + 1e-5) for c in clips]
    values, mask = torch.zeros(4, 1, 24000), torch.zeros(4, 24000, dtype=torch.long)
    for i, c in enumerate(clips):
        values[i, 0, : len(c)], mask[i, : len(c)] = torch.tensor(c), 1
    text = [[5, 6, 6, 7], [5, 4, 5, 6, 7, 8, 8, 9], [10, 11], [12]]
    labels, long = np.zeros((4, 10), np.int32), np.array([len(t) for t in text])
    for i, t in enumerate(text):
        labels[i, : len(t)] = t
    theirs = model(input_values=values, padding_mask=mask, labels=torch.tensor(np.where(np.arange(10) < long[:, None], labels, -100)).long())
    theirs.loss.backward()

    def loss(p):
        scores, frames = J.forward(p, jnp.asarray(x), jnp.asarray(LENGTHS), cfg, remat=True)
        return jnp.mean(J.ctc_loss(jax.nn.log_softmax(scores), frames, jnp.asarray(labels), jnp.asarray(long), cfg["blank"]) / long)

    scores, frames = J.forward(p, jnp.asarray(x), jnp.asarray(LENGTHS), cfg)
    for i, n in enumerate(np.asarray(frames)):
        assert np.abs(np.asarray(scores)[i, :n] - theirs.logits[i, :n].detach().numpy()).max() < 1e-4
    value, grads = jax.value_and_grad(loss)(p)
    assert float(value) == pytest.approx(theirs.loss.item(), rel=1e-5)
    ours, compared = J.unstack(grads, np.float32), 0
    for name, w in model.named_parameters():
        if "conv_layers" not in name:  # never trained
            g = w.grad.numpy()
            assert np.abs(ours[name] - g).max() < 1e-3 * np.abs(g).max() + 1e-4, name
            compared += 1
    assert compared == 2 * (2 + 2 * 8 + 3)


def test_a_saved_model_opens_in_transformers(tmp_path):
    torch = pytest.importorskip("torch")
    pytest.importorskip("transformers", "5.27")
    from transformers import AutoModelForCTC

    folder = tiny.base(tmp_path / "base")
    J.save_params(J.load_params(folder), folder, tmp_path / "copy")
    a, b = (AutoModelForCTC.from_pretrained(f, dtype=torch.float32).state_dict() for f in (folder, tmp_path / "copy"))
    assert a.keys() == b.keys() and all(torch.allclose(a[k], b[k], atol=2e-3) for k in a)
    assert (tmp_path / "copy/tokenizer.json").exists()


def test_a_clip_does_not_hear_its_padding(tmp_path):
    folder = tiny.base(tmp_path / "base")
    p, cfg, x = J.load_params(folder), J.read_config(folder), sound()
    many, frames = J.forward(p, jnp.asarray(x), jnp.asarray(LENGTHS), cfg)
    alone, n = J.forward(p, jnp.asarray(x[2:3, :9000]), jnp.asarray(LENGTHS[2:3]), cfg)
    assert int(n[0]) == int(frames[2]) == J.frames_of(9000, cfg)
    assert np.abs(np.asarray(many)[2, : int(n[0])] - np.asarray(alone)[0, : int(n[0])]).max() < 1e-4


def test_ctc_counts_every_way_to_say_a_text():
    rng = np.random.default_rng(1)
    logp = np.log(rng.dirichlet(np.ones(4), size=(3, 6)))
    texts, frames = [[1, 1], [2, 3, 1], []], np.array([6, 5, 4])
    labels = np.array([(t + [0, 0, 0])[:3] for t in texts])
    got = J.ctc_loss(jnp.asarray(logp, jnp.float32), jnp.asarray(frames), jnp.asarray(labels), jnp.array([2, 3, 0]), 0)
    for i, (t, n) in enumerate(zip(texts, frames)):
        total = 0.0
        for path in itertools.product(range(4), repeat=int(n)):
            said = [c for k, c in enumerate(path) if c and (k == 0 or path[k - 1] != c)]
            if said == t:
                total += np.exp(sum(logp[i, k, c] for k, c in enumerate(path)))
        assert float(got[i]) == pytest.approx(-np.log(total), rel=1e-4)
    # Too short for its text: no finite answer, which the trainer leaves out.
    assert float(J.ctc_loss(jnp.asarray(logp[:1, :2], jnp.float32), jnp.array([2]), jnp.array([[1, 1]]), jnp.array([2]), 0)[0]) > 1e20
