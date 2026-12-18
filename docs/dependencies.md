# Dependency pins

The runtime is pinned for reproducibility. These are the ranges that were
tested; changing a pin means rerunning `pytest` and at least one short song on
MPS and CPU.

| package | pin | why |
| --- | --- | --- |
| torch (macOS) | `2.14.1` | 2.10's MPS SDPA writes past its scratch buffers once the decode cache holds 1,024 keys, so the same seed can produce different songs (m-a-p YuE issue #268). 2.13+ also fixes the MPS causal-mask bug and speeds prefill; 2.14.1 is the tested wheel. |
| torch (other) | `2.10.0` | the CUDA fast path (vllm 0.19 / triton 3.6) and `cuda_graph.py` target 2.10. |
| transformers | `4.57.6` | latest 4.x. Transformers 5.x changes `DynamicCache`/`generate` enough that the custom cached-attention path fails four model tests; the migration is tracked separately. |
| accelerate | `1.16.0` | 1.13 and earlier are affected by GHSA-4j2p-28q2-5m79 (path traversal in sharded checkpoint `weight_map` entries). 1.15+ fixes it; 1.16 is tested with transformers 4.57.6. |
| huggingface-hub | `0.36.2` | transformers 4.x requires `<1.0`; hub 2.x only arrives with the transformers 5 migration. |
| mlx | `>=0.30` | the token engine and synthesis path; 0.32.4 is tested. |
| coremltools | `>=9.0` | offline MIL generation only; never imported at run time on the ANE path. |

## Transformers security notes

`transformers` 4.57.6 is covered by advisories whose fixes are in 5.x. The
affected code paths are not used by YuE Studio: models load through the
repository's own `YuE2ForCausalLM` / `YuE2VAE` classes rather than `AutoModel`,
`Trainer` is not used, and model code is copied from the reviewed local
implementation instead of executed from a repository. The critical
`_attn_implementation_internal` RCE (GHSA-29pf-2h5f-8g72) is in the `AutoModel`
loader. Keep this in mind before pointing the model field at an untrusted Hub
repository. Moving to transformers 5 will also require huggingface-hub 2.x and
changes to `modeling_yue2.py`'s cache and generation code.
