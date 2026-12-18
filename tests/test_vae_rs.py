"""Single-file VAE decoders (YuE2-VAE-RS) resolve and hash like a model directory."""
import importlib.util
from pathlib import Path

import pytest

from yue2.storage import model_identity, resolve_vae


def test_resolve_vae_accepts_a_local_decoder_file(tmp_path):
    decoder = tmp_path / "YuE2-VAE-RS-x3_v1.safetensors"
    decoder.write_bytes(b"decoder")
    assert resolve_vae(str(decoder)) == decoder.resolve()


def test_resolve_vae_rejects_a_missing_file_name(tmp_path):
    with pytest.raises(FileNotFoundError):
        resolve_vae(str(tmp_path / "missing.safetensors"))


def test_model_identity_hashes_a_single_decoder_file(tmp_path):
    decoder = tmp_path / "YuE2-VAE-RS-x3_v1.safetensors"
    decoder.write_bytes(b"decoder")
    identity = model_identity(decoder)
    assert set(identity["files"]) == {decoder.name}
    assert identity["files"][decoder.name]["bytes"] == len(b"decoder")
    assert identity["config_sha256"] is None


def test_resolve_vae_parses_a_hub_subfolder_path(monkeypatch, tmp_path):
    calls = {}

    def fake_download(repo, filename, **kwargs):
        calls["repo"], calls["filename"] = repo, filename
        target = tmp_path / "cached.safetensors"
        target.write_bytes(b"decoder")
        return str(target)

    import huggingface_hub
    monkeypatch.setattr(huggingface_hub, "hf_hub_download", fake_download)
    path = resolve_vae("goldhub/YuE2-VAE-RS-x3/VAE-RS/YuE2-VAE-RS-x3_v3.1.safetensors")
    assert path == (tmp_path / "cached.safetensors").resolve()
    assert calls == {"repo": "goldhub/YuE2-VAE-RS-x3",
                     "filename": "VAE-RS/YuE2-VAE-RS-x3_v3.1.safetensors"}


def _worker():
    """Load tools/yue2_worker.py without starting the model (stdlib + yue2.locks only)."""
    spec = importlib.util.spec_from_file_location("yue2_worker", Path(__file__).resolve().parents[1] / "tools" / "yue2_worker.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def test_vae_tile_auto_and_override():
    worker = _worker()
    assert worker.vae_core_frames(16, 0) == 512
    assert worker.vae_core_frames(23.9, 0) == 512
    assert worker.vae_core_frames(24, 0) == 1024
    assert worker.vae_core_frames(64, 0) == 1024
    assert worker.vae_core_frames(16, 512) == 512
    assert worker.vae_core_frames(64, 1024) == 1024
