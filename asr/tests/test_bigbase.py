import functools
import http.server
import json
import threading

import numpy as np
import pytest

from ghag import bigbase
from ghag.jaxmodel import load_params

torch = pytest.importorskip("torch")
pytest.importorskip("safetensors")


class Ranges(http.server.SimpleHTTPRequestHandler):
    def do_GET(self):
        a, b = map(int, self.headers["Range"].removeprefix("bytes=").split("-"))
        d = open(self.translate_path(self.path), "rb").read()[a : b + 1]
        self.send_response(206)
        self.send_header("Content-Length", str(len(d)))
        self.end_headers()
        self.wfile.write(d)

    def log_message(self, *a):
        pass


def test_a_checkpoint_on_the_web_becomes_a_folder(tmp_path):
    r = lambda *s: torch.randn(*s)
    m = {"encoder_frontend.feature_extractor.layers.0.conv.weight": r(4, 1, 10), "encoder_frontend.model_dim_proj.weight": r(16, 4),
         "encoder_frontend.pos_encoder.conv.weight_g": r(1, 1, 8).abs(), "encoder_frontend.pos_encoder.conv.weight_v": r(16, 1, 8), "final_proj.bias": r(9)}
    for i in range(2):
        m |= {f"encoder.layers.{i}.self_attn.q_proj.weight": r(16, 16), f"encoder.layers.{i}.ffn.inner_proj.weight": r(64, 16)}
    torch.save({"model": m}, tmp_path / "x.pt")
    like = tmp_path / "like"
    like.mkdir()
    (like / "config.json").write_text(json.dumps(dict(vocab_size=9, audio_config=dict(num_hidden_layers=9, num_attention_heads=4))))
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), functools.partial(Ranges, directory=tmp_path))
    threading.Thread(target=server.serve_forever, daemon=True).start()
    out = bigbase.make(tmp_path / "out", like, f"http://127.0.0.1:{server.server_port}/x.pt")
    server.shutdown()
    got = load_params(out)
    close = lambda a, b: np.testing.assert_allclose(a, b, atol=2e-3)
    close(got["layers.attention.q_proj.weight"][1], m["encoder.layers.1.self_attn.q_proj.weight"])
    close(got["layers.feed_forward.intermediate_dense.weight"][0], m["encoder.layers.0.ffn.inner_proj.weight"])
    close(got["ctc_head.bias"], m["final_proj.bias"])
    pos = m["encoder_frontend.pos_encoder.conv.weight_v"], m["encoder_frontend.pos_encoder.conv.weight_g"]
    close(got["encode_positions.conv.weight"], torch._weight_norm(*pos, 2))
    config = json.loads((out / "config.json").read_text())
    assert config["audio_config"] == dict(num_hidden_layers=2, num_attention_heads=4, hidden_size=16, intermediate_size=64) and config["vocab_size"] == 9


def test_a_checkpoint_can_run_nothing(tmp_path):
    import io
    import pickle

    with pytest.raises(pickle.UnpicklingError):
        bigbase._Arrays(io.BytesIO(pickle.dumps(print))).load()
