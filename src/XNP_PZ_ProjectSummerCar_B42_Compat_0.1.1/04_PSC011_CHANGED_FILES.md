# PSC 0.1.1 文件说明

## 生产文件

- `mod.info`
- `42/mod.info`
- `42/media/lua/server/zz_XNP_PSC_B42_VirtualVehicleCompat.lua`

## 用户文档

- `README_CN.md`
- `CHANGELOG.md`
- `COMPAT_ACTIVE_DIAGNOSTIC.md`
- `INSTALL_ORDER.md`
- `ROLLBACK.md`
- `STATIC_AUDIT.md`
- `03_PSC011_ROOT_CAUSE_AND_PATCH.md`
- `04_PSC011_CHANGED_FILES.md`
- `05_PSC011_TEST.md`
- `FINAL_REPORT.md`

## 测试工具

- `tools/KahluaSyntaxCheck.java`
- `tools/psc011_offline_harness/`
- `tools/psc011_runtime_fixture_mod/`
- `tools/run_psc011_checks.ps1`
- `tools/run_psc011_isolated_runtime.ps1`
- `tools/R30_PSC011_FocusAndF3.ps1`

测试工具不修改生产回调语义。运行夹具使用独立 Mod ID，仅用于隔离验收。
