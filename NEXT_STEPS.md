# 2.3.0.30 发布后的下一步

1. 在 GitHub Release 页面确认 `v2.3.0.30` 的 SOURCE ZIP 与 SHA256 sidecar 均可下载。
2. 下载后复核外层 SHA256，并用 ZIP 内 `SHA256SUMS.txt` 复核内部文件。
3. Test 与 Stable 只启用一个通道；PSC 兼容模块仅在需要 Project Summer Car 兼容时启用。
4. 完成仍待用户观察的长途驾驶场景，并将结果作为新证据追加到后续版本，不回写已发布的 2.3.0.30 `src/`。
5. 后续开发先阅读 `docs/2.3.0.30/R30_RELEASE_VALIDATION_SUMMARY.md`、`RELEASE_ADVISORIES.md` 和 `SOURCE_PROVENANCE.md`。

Canonical repository: `https://github.com/XN-PHL/XNP-Gensokyo-Trait-System`