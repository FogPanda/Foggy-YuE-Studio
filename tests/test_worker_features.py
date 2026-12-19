"""Worker side of the decoder comparison and same-seed, other-model re-render."""
import importlib.util
import json
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]


def _worker():
    spec = importlib.util.spec_from_file_location("yue2_worker_features", ROOT / "tools" / "yue2_worker.py")
    module = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = module
    spec.loader.exec_module(module)
    return module


def _events(capsys):
    out = []
    for line in capsys.readouterr().out.splitlines():
        if line.strip():
            out.append(json.loads(line))
    return out


def test_worker_switches_model_and_drops_the_old_pipeline(monkeypatch):
    worker = _worker()
    released, closed = [], []

    class OldPipeline:
        _model = object()

        def close(self):
            closed.append("old")

    old = OldPipeline()
    worker.PIPE = old
    worker.PIPE_MODEL = "goldhub/YuE2-RS-FTW-4.6B"

    def fake_release(deep=False):
        released.append(deep)

    monkeypatch.setattr(worker, "release", fake_release)

    created = []

    class FakePipeline:
        _chain_decoder = False
        vae_core_frames = 1024

        def __init__(self, model_id, **kwargs):
            self.model_id = model_id
            self.kwargs = kwargs
            self._model = None
            created.append(model_id)

        def _load_model(self):
            self._model = object()
            return self._model

        def close(self):
            pass

    class FakeClass:
        @staticmethod
        def from_pretrained(model_id, **kwargs):
            return FakePipeline(model_id, **kwargs)

    import yue2
    monkeypatch.setattr(yue2, "YuE2Pipeline", FakeClass)

    pipe = worker.pipeline("m-a-p/YuE2-3B")
    assert created == ["m-a-p/YuE2-3B"]
    assert worker.PIPE_MODEL == "m-a-p/YuE2-3B"
    assert closed == ["old"]
    assert released == [True]
    assert isinstance(pipe, FakePipeline)

    # Asking for the model that is already loaded reuses it without reloading.
    assert worker.pipeline("m-a-p/YuE2-3B") is pipe
    assert created == ["m-a-p/YuE2-3B"]


def test_generation_and_render_are_refused_while_another_model_is_loaded():
    worker = _worker()
    worker.ALT_ACTIVE.set()
    with pytest.raises(RuntimeError, match="Another model"):
        worker.submit_generate({"style": "pop", "lyrics": "[Verse]\nhi"})
    with pytest.raises(RuntimeError, match="Another model"):
        worker.submit_render({"path": "/tmp/song1/audio.flac"})
    worker.ALT_ACTIVE.clear()


def test_bakeoff_is_refused_and_reports_failed_while_songs_are_live(tmp_path, capsys):
    worker = _worker()
    song = tmp_path / "run" / "song1"
    song.mkdir(parents=True)
    worker.SCHED.songs.append(object())
    try:
        worker.run_bakeoff({"path": str(song / "audio.flac")})
    finally:
        worker.SCHED.songs.clear()
    events = [e for e in _events(capsys) if e.get("event") == "bakeoff"]
    assert events and events[-1]["stage"] == "failed"
    assert "Wait for the current songs" in events[-1]["message"]
    assert events[-1]["path"] == str(song / "audio.flac")
    assert not worker.ALT_LOCK.locked() and not worker.ALT_ACTIVE.is_set()


def test_rerender_is_refused_while_songs_are_live(tmp_path, capsys):
    worker = _worker()
    song = tmp_path / "run" / "song1"
    song.mkdir(parents=True)
    worker.SCHED.songs.append(object())
    try:
        worker.run_rerender({"path": str(song / "audio.flac"), "model": "m-a-p/YuE2-3B"})
    finally:
        worker.SCHED.songs.clear()
    events = [e for e in _events(capsys) if e.get("event") == "rerender"]
    assert events and events[-1]["stage"] == "failed"
    assert "Wait for the current songs" in events[-1]["message"]
    assert not worker.ALT_LOCK.locked() and not worker.ALT_ACTIVE.is_set()


def test_a_failed_ane_solve_falls_back_to_the_gpu_queue(monkeypatch, capsys):
    worker = _worker()
    import threading

    ticks = []
    worker.SCHED = type("FakeScheduler", (), {
        "cv": threading.Condition(),
        "ane_synth": object(),
        "ane_prefill": True,
        "tick": lambda self: ticks.append(True),
    })()

    states = []

    class FakeSong:
        label = "run/song1"
        path = "/tmp/run/song1/audio.flac"
        wants_ane = True
        program_failed = False

        def set_state(self, state, detail="", **extra):
            states.append((state, detail, extra))

    song = FakeSong()
    worker.fall_back_to_gpu(song, IndexError("list index out of range"))

    assert song.wants_ane is False and song.program_failed is True
    assert worker.SCHED.ane_synth is None and worker.SCHED.ane_prefill is False
    assert states == [(worker.SYNTH_WAIT, "waiting for the GPU", {"engine": "mlx"})]
    assert ticks == [True]
    logs = [e["message"] for e in _events(capsys) if e.get("event") == "log"]
    assert any("Neural Engine failed" in m and "list index out of range" in m for m in logs)


def test_a_compile_rejection_is_reported_as_a_compile_failure(capsys):
    worker = _worker()
    import threading

    worker.SCHED = type("FakeScheduler", (), {
        "cv": threading.Condition(),
        "ane_synth": None,
        "ane_prefill": False,
        "tick": lambda self: None,
    })()

    class FakeSong:
        label = "run/song1"
        path = "/tmp/run/song1/audio.flac"
        wants_ane = True
        program_failed = False

        def set_state(self, state, detail="", **extra):
            pass

    worker.fall_back_to_gpu(FakeSong(), RuntimeError("compile needs coremltools (missing); pip install"))
    logs = [e["message"] for e in _events(capsys) if e.get("event") == "log"]
    assert any("cannot compile" in m for m in logs)


def test_rerender_without_a_model_is_reported(tmp_path, capsys):
    worker = _worker()
    song = tmp_path / "run" / "song1"
    song.mkdir(parents=True)
    worker.run_rerender({"path": str(song / "song1" / "audio.flac")})
    events = [e for e in _events(capsys) if e.get("event") == "rerender"]
    assert events and events[-1]["stage"] == "failed"
    assert events[-1]["message"] == "No model chosen"


def test_set_state_emits_the_waiting_flag(capsys):
    worker = _worker()
    song = type("S", (), {"path": "/run/song1/audio.flac", "priority": 2, "state": None})()
    worker.Song.set_state(song, worker.SYNTH_WAIT, "waiting")
    events = _events(capsys)
    assert events[0]["event"] == "stage" and events[0]["stage"] == "synth"
    assert events[1]["event"] == "waiting" and events[1]["waiting"] is True

    worker.Song.set_state(song, worker.SYNTHING, "preparing")
    events = _events(capsys)
    assert events[0]["event"] == "stage" and events[0]["stage"] == "synth"
    assert events[1]["event"] == "waiting" and events[1]["waiting"] is False


def test_reorder_moves_only_waiting_songs_among_their_slots(capsys):
    import threading
    worker = _worker()
    sched = worker.Scheduler()
    sched.tick = lambda: None

    def fake(path, state, priority):
        return type("S", (), {"path": path, "state": state, "priority": priority,
                              "cancel": threading.Event()})()

    running = fake("/run/song1/audio.flac", worker.SYNTHING, 1)
    waiting_a = fake("/run/song2/audio.flac", worker.SYNTH_WAIT, 2)
    waiting_b = fake("/run/song3/audio.flac", worker.RENDER_WAIT, 3)
    waiting_c = fake("/run/song4/audio.flac", worker.QUEUED, 4)
    sched.songs = [running, waiting_a, waiting_b, waiting_c]

    sched.reorder(["/run/song3/audio.flac", "/run/song2/audio.flac"])
    assert (running.priority, waiting_b.priority, waiting_a.priority, waiting_c.priority) == (1, 2, 3, 4)
    event = next(e for e in _events(capsys) if e.get("event") == "reordered")
    assert [(s["path"], s["priority"]) for s in event["songs"]] == [
        ("/run/song3/audio.flac", 2), ("/run/song2/audio.flac", 3), ("/run/song4/audio.flac", 4)]


def test_schedule_starts_nothing_while_paused():
    import threading
    worker = _worker()
    sched = worker.Scheduler()
    sched.songs = [type("S", (), {"path": "/a", "state": worker.QUEUED, "priority": 1,
                                  "cancel": threading.Event(),
                                  "mode": "full", "needs_plan": True, "abc_sampling": None,
                                  "semantic_sampling": None, "request": type("R", (), {"cfg_scale": None})(),
                                  "model": None})()]
    worker.PAUSED.set()
    try:
        assert sched.schedule() == []
    finally:
        worker.PAUSED.clear()


def test_pause_holds_a_stage_until_resumed_or_cancelled():
    import threading
    import time
    worker = _worker()
    worker.PAUSED.set()
    try:
        worker.wait_if_paused(lambda: True)          # a cancelled song does not stay held

        resumed = threading.Event()

        def unpause():
            time.sleep(0.05)
            worker.PAUSED.clear()
            resumed.set()

        threading.Thread(target=unpause, daemon=True).start()
        worker.wait_if_paused(lambda: False)
        assert resumed.is_set()
    finally:
        worker.PAUSED.clear()
