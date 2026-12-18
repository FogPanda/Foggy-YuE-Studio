"""Length buckets and weight-pool sizing for the Neural Engine runtime (no engine needed)."""
from pathlib import Path
from types import SimpleNamespace

import numpy as np
import pytest

from yue2.ane import runtime


def test_bucket_rounds_up_to_at_least_one_step():
    assert runtime.bucket(1, 512) == 512
    assert runtime.bucket(512, 512) == 512
    assert runtime.bucket(513, 512) == 1024


def test_buckets_for_accepts_a_pair_or_an_engine():
    class Engine:
        nar_length, ar_length = 700, 1500

    assert runtime.buckets_for((700, 1500)) == (1024, 2048)
    assert runtime.buckets_for(Engine()) == (1024, 2048)


def test_shallow_models_map_every_layer(monkeypatch):
    monkeypatch.setattr(runtime, "WEIGHT_POOL", 0)
    assert runtime.weight_pool_size(28) == 28
    assert runtime.weight_pool_size(12) == 12


def test_deep_models_cycle_through_a_window_sized_pool(monkeypatch):
    monkeypatch.setattr(runtime, "WEIGHT_POOL", 0)
    assert runtime.weight_pool_size(38) == runtime.MAX_WEIGHT_LAYERS
    monkeypatch.setattr(runtime, "WEIGHT_POOL", 16)
    assert runtime.weight_pool_size(38) == 16


def test_missing_coremltools_surfaces_as_a_compile_failure(monkeypatch, tmp_path):
    # The worker falls back to the GPU when compilation fails, so a missing coremltools must
    # arrive as a "compile ..." RuntimeError, not a raw ModuleNotFoundError that kills the song.
    config = SimpleNamespace(hidden_size=2048, num_attention_heads=16, num_key_value_heads=4,
                             head_dim=128, rms_norm_eps=1e-6)

    def unavailable(*args, **kwargs):
        raise ModuleNotFoundError("No module named 'coremltools'", name="coremltools")

    monkeypatch.setattr(runtime, "build_program", unavailable)
    monkeypatch.setattr(runtime, "CACHE", tmp_path)
    programs = runtime.LayerPrograms(SimpleNamespace(config=config), "test")
    with pytest.raises(RuntimeError, match=r"^compile needs coremltools"):
        programs.ensure(512, 512)


def test_deep_model_binds_past_the_pool_size_without_an_index_error(monkeypatch):
    # YuE2-RS has 38 layers but keeps only 28 weight surfaces mapped; binding layer 28+
    # must cycle back to slot 0 instead of indexing past the end of the list.
    monkeypatch.setattr(runtime, "WEIGHT_POOL", 0)
    monkeypatch.setattr(runtime, "weight_input_shapes", lambda *args, **kwargs: {"a": (1,)})

    class FakeSurface:
        def __init__(self, nbytes):
            self.nbytes = nbytes
            self.value = None

        def write(self, array):
            self.value = array

        def free(self):
            pass

    monkeypatch.setattr(runtime, "Surface", FakeSurface)
    monkeypatch.setattr(runtime, "nar_layer_state", lambda model, layer: layer)
    monkeypatch.setattr(runtime, "arrays_from_state", lambda state, config: {"a": np.array([state])})

    # The real goldhub/YuE2-RS-FTW-4.6B_v2 config: 38 layers, 8 KV heads.
    config = SimpleNamespace(hidden_size=2048, num_attention_heads=16, num_key_value_heads=8,
                             head_dim=128, rms_norm_eps=1e-6, intermediate_size=6144)
    model = SimpleNamespace(config=config, model=SimpleNamespace(layers=[object()] * 38))
    weights = runtime.WeightSurfaces(model)

    assert weights.pool == 28
    inputs = {}
    weights.bind(28, 2, inputs)
    assert set(inputs) == {"w0_a", "w1_a"}
    assert weights.holding[0] == 28
    assert weights.holding[1] == 29

    weights.bind(36, 2, inputs)
    assert weights.holding[8] == 36
    assert weights.holding[9] == 37

    # Walk the whole stack twice, the way velocity() does (two binds per solver step), and
    # check every layer lands in its slot without running off the end of the pool.
    for _ in range(2):
        for first in range(0, 38, 2):
            inputs = {}
            weights.bind(first, 2, inputs)
            assert set(inputs) == {"w0_a", "w1_a"}
            assert weights.holding[first % weights.pool] == first
            assert weights.holding[(first + 1) % weights.pool] == first + 1


def test_isolated_compile_runs_in_a_child_and_parses_seconds(monkeypatch, tmp_path):
    calls = []

    def fake_run(cmd, **kwargs):
        calls.append((cmd, kwargs))
        return SimpleNamespace(returncode=0, stdout='{"seconds": 12.5}\n', stderr="")

    monkeypatch.setattr(runtime.subprocess, "run", fake_run)
    hwx = tmp_path / "hwx-test" / "model.hwx"
    assert runtime.compile_hwx_isolated("/tmp/mil", hwx, {"A": True}) == 12.5
    assert calls and calls[0][0][:3] == [runtime.sys.executable, "-m", "yue2.ane.compile"]
    assert calls[0][0][3:] == ["/tmp/mil", str(hwx), '{"A": true}']


def test_isolated_compile_contains_a_segfault(monkeypatch, tmp_path):
    monkeypatch.setattr(runtime.subprocess, "run",
                        lambda *a, **k: SimpleNamespace(returncode=-11, stdout="", stderr="segfault"))
    out = tmp_path / "hwx-test"
    out.mkdir()
    (out / "model.hwx.additional_weights.bin").write_bytes(b"partial")
    with pytest.raises(runtime.CompilerCrash, match="signal 11"):
        runtime.compile_hwx_isolated("/tmp/mil", out / "model.hwx")
    assert not out.exists()                 # no partial output left for the next open


def test_isolated_compile_reports_a_normal_compiler_rejection(monkeypatch, tmp_path):
    monkeypatch.setattr(runtime.subprocess, "run",
                        lambda *a, **k: SimpleNamespace(returncode=1, stdout="", stderr="ANECCompile returned 5"))
    with pytest.raises(RuntimeError, match="ANECCompile returned 5"):
        runtime.compile_hwx_isolated("/tmp/mil", tmp_path / "hwx-test" / "model.hwx")


def test_a_failed_bucket_build_is_not_retried_in_the_same_process(monkeypatch, tmp_path):
    config = SimpleNamespace(hidden_size=2048, num_attention_heads=16, num_key_value_heads=8,
                             head_dim=128, rms_norm_eps=1e-6, intermediate_size=6144)
    programs = runtime.LayerPrograms(SimpleNamespace(config=config), "test")
    d = tmp_path / "bucket"
    d.mkdir()
    (d / "meta.json").write_text("{}")
    monkeypatch.setattr(programs, "directory", lambda S, P: d)

    calls = []

    def crash(directory, load=True):
        calls.append(directory)
        raise runtime.CompilerCrash("compile process killed by signal 11")

    monkeypatch.setattr(runtime, "Program", crash)
    with pytest.raises(runtime.CompilerCrash):
        programs._build(512, 512)
    with pytest.raises(RuntimeError, match="signal 11"):
        programs._build(512, 512)
    assert len(calls) == 1                  # precompile and run_ane cannot both pay the crash


def test_a_crashed_compile_marks_the_bucket_and_falls_back_to_the_gpu(monkeypatch, tmp_path):
    marker = tmp_path / "marker.json"
    hwx = tmp_path / "hwx" / "model.hwx"
    monkeypatch.setattr(runtime, "Lib", SimpleNamespace(get=lambda: SimpleNamespace(lib=object())))
    monkeypatch.setattr(runtime, "input_names", lambda d: ["x"])
    monkeypatch.setattr(runtime, "hwx_path", lambda d: hwx)
    monkeypatch.setattr(runtime, "crash_marker", lambda d: marker)

    def crash(directory, path):
        raise runtime.CompilerCrash("compile process killed by signal 11")

    monkeypatch.setattr(runtime, "compile_hwx_isolated", crash)
    opened = []
    monkeypatch.setattr(runtime.Program, "_open", lambda self, d, path, load: opened.append(path) or 1)

    with pytest.raises(runtime.CompilerCrash, match="signal 11"):
        runtime.Program(tmp_path, load=False)
    assert marker.exists() and "signal 11" in marker.read_text()
    assert opened == []                     # neither the service nor a partial hwx is tried

    # The next Program for this bucket does not run ANECCompile again on this engine build.
    monkeypatch.setattr(runtime, "compile_hwx_isolated",
                        lambda *a: pytest.fail("the in-process compiler was tried again"))
    with pytest.raises(runtime.CompilerCrash, match="crashed for this bucket"):
        runtime.Program(tmp_path, load=False)
    assert opened == []


def test_hwx_path_is_disk_cache_only_for_inprocess_compiles(monkeypatch):
    monkeypatch.setattr(runtime, "program_tag", lambda: "testtag")
    monkeypatch.setattr(runtime, "INPROCESS", True)
    assert runtime.hwx_path("/tmp/program") == Path("/tmp/program/hwx-testtag/model.hwx")
    monkeypatch.setattr(runtime, "INPROCESS", False)
    assert runtime.hwx_path("/tmp/program") is None
