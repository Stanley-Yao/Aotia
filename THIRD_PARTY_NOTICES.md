# Third-party notices

The root MIT license covers Aotia-owned source only. Retain upstream notices when redistributing dependencies or models.

| Component | License | Source / notice |
| --- | --- | --- |
| Sparkle 2.9.6 | MIT | https://github.com/sparkle-project/Sparkle/tree/2.9.6 |
| llama.cpp / STQ runtime | MIT | https://github.com/ggml-org/llama.cpp/tree/1e411d8f5a1e23525fa3265dfb4bd76265465397 · `docs/llama-runtime-LICENSE` |
| Hy-MT2 compact GGUF | Apache-2.0 | https://huggingface.co/tencent/Hy-MT2-1.8B-1.25Bit-GGUF · `models/LICENSE-1.25bit.txt` |
| Hy-MT2 Q4 GGUF | Apache-2.0 | https://huggingface.co/tencent/Hy-MT2-1.8B-GGUF · `models/LICENSE.txt` |

The compact-model compatibility conversion changes header enum IDs, not weight data. `docs/stq-conversion.json` records the conversion and checksums. Model weights and runtime binaries are not committed.

Website/backend dependencies are pinned in their package lockfiles. Their own license notices accompany npm-installed packages; redistribution of built bundles must preserve applicable notices. Apple Translation and macOS frameworks are supplied by Apple and are not part of the MIT grant.
