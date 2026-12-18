"""The YuE2-VAE-RS 256 chain is a folder of two decoders (U1 + D256), not a single file."""
from pathlib import Path

import pytest

from yue2.storage import chain_files, model_identity, resolve_vae


def chain_dir(tmp_path):
    folder = tmp_path / "VAE-RS"
    folder.mkdir()
    (folder / "YuE2-VAE-RS-U1_v1_165K.safetensors").write_bytes(b"u1")
    (folder / "YuE2-VAE-RS-D256_v1_60K.safetensors").write_bytes(b"d256")
    return folder


def test_chain_files_finds_both_halves(tmp_path):
    folder = chain_dir(tmp_path)
    u1, d256 = chain_files(folder)
    assert u1.name == "YuE2-VAE-RS-U1_v1_165K.safetensors"
    assert d256.name == "YuE2-VAE-RS-D256_v1_60K.safetensors"


def test_chain_files_ignores_a_single_file_or_a_plain_folder(tmp_path):
    (tmp_path / "YuE2-VAE-RS-x3_v3.1.safetensors").write_bytes(b"x3")
    assert chain_files(tmp_path) is None
    assert chain_files(tmp_path / "YuE2-VAE-RS-x3_v3.1.safetensors") is None


def test_resolve_vae_accepts_a_local_chain_folder(tmp_path):
    folder = chain_dir(tmp_path)
    assert resolve_vae(str(folder)) == folder.resolve()


def test_resolve_vae_downloads_only_the_chain_files_from_a_hub_subfolder(monkeypatch, tmp_path):
    calls = {}

    def fake_download(repo, **kwargs):
        calls["repo"], calls["patterns"] = repo, kwargs["allow_patterns"]
        folder = chain_dir(tmp_path)
        return str(folder.parent)

    import huggingface_hub
    monkeypatch.setattr(huggingface_hub, "snapshot_download", fake_download)
    folder = resolve_vae("goldhub/YuE2-VAE-RS-x3/VAE-RS")
    assert folder == (tmp_path / "VAE-RS").resolve()
    assert calls["repo"] == "goldhub/YuE2-VAE-RS-x3"
    assert calls["patterns"] == ["VAE-RS/*U1*.safetensors", "VAE-RS/*D256*.safetensors"]


def test_resolve_vae_rejects_a_hub_subfolder_without_the_chain(monkeypatch, tmp_path):
    import huggingface_hub
    monkeypatch.setattr(huggingface_hub, "snapshot_download", lambda repo, **kwargs: str(tmp_path))
    with pytest.raises(FileNotFoundError):
        resolve_vae("goldhub/YuE2-VAE-RS-x3/VAE-RS")


def test_model_identity_hashes_a_chain_folder_without_a_config(tmp_path):
    folder = chain_dir(tmp_path)
    identity = model_identity(folder)
    assert set(identity["files"]) == {"YuE2-VAE-RS-U1_v1_165K.safetensors",
                                      "YuE2-VAE-RS-D256_v1_60K.safetensors"}
    assert identity["config_sha256"] is None
