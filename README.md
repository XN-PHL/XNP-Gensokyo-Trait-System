# XNP 幻想乡特质系统

《僵尸毁灭工程》Build **42.20** · 模组 **2.3.0.30**

**[下载 v2.3.0.30 源码包（ZIP）](https://github.com/XN-PHL/XNP-Gensokyo-Trait-System/releases/download/v2.3.0.30/XNP_PZ_2.3.0.30_FINAL_SOURCE_RELEASE_20260826.zip)** · [版本说明与校验文件](https://github.com/XN-PHL/XNP-Gensokyo-Trait-System/releases/tag/v2.3.0.30)

解压后打开 `SOURCE/`，按用途选一个通道。**稳定版和测试版只能启用一个。**

- **日常游玩**选 `XNP_Stable_2.3.0.30`。
- **参与测试**选 `XNP_Test_2.3.0.30`。
- **使用 Project Summer Car** 时，先启用该依赖，再启用 `PSC_Compat_0.1.1`。[兼容模块启用顺序](src/XNP_PZ_ProjectSummerCar_B42_Compat_0.1.1/INSTALL_ORDER.md)

稳定版已完成五日运行测试。玩家长途驾驶观察仍待完成。[已知事项](docs/2.3.0.30/RELEASE_ADVISORIES.md)

## XNP Gensokyo Trait System

Current release: `2.3.0.30` for Project Zomboid Build `42.20`.

This repository publishes two mutually exclusive XNP channels plus the Project Summer Car compatibility module:

- Test Mod ID: `XNP_PZ_DistanceRunnerTrait_Test`
- Stable Mod ID: `XNP_PZ_DistanceRunnerTrait`
- PSC compatibility Mod ID: `XNP_PZ_ProjectSummerCar_B42_Compat`, version `0.1.1`
- Build marker: `XNP_V2_2330_PURPLE_STABLE_5DAY_CHANNEL_AUTHORITY_REPAIR_Z`

R30 closed all 437 sandbox options and 1,311 typed cases, passed six representative engine-effect gates, passed the Stable five-day run, and passed PSC 0.1.1 compatibility. Release status is `PASS_WITH_ADVISORIES`; the user-driven long-drive observation remains pending.

Start with [`docs/2.3.0.30/README.md`](docs/2.3.0.30/README.md), then read the validation summary, advisories, source provenance, and checksums in the same directory. Test and Stable must not be enabled together.
