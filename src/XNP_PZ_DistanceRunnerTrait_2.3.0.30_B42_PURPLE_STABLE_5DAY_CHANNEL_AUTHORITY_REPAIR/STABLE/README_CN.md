# XNP 幻想乡特质系统 V2 2.3.0.30 Stable

这是 Project Zomboid Build 42.20 的独立稳定版 SOURCE，用于修复紫色技能在 Test/Stable 之间串用冷却计时单位的问题。

- Mod ID：`XNP_PZ_DistanceRunnerTrait`
- 通道：`B42_20_STABLE_LOCAL`
- 紫色冷却权威：游戏世界日
- 默认冷却：5 个游戏日
- Build marker：`XNP_V2_2330_PURPLE_STABLE_5DAY_CHANNEL_AUTHORITY_REPAIR_Z`
- 实机状态：`NOT_TESTED`

稳定版发现活动的真实秒冷却时，会备份旧字段并从当前世界时间重建 5 日或用户配置的游戏日截止时间。一次性标记 `PurpleStableDefaultRevision=2330_5D` 只把旧自动默认或无法证明为自定义的 7 日修订为 5 日；修订后用户仍可主动设回 7 日。

Test 与 Stable 只能启用一个。本 SOURCE 未被 Codex 安装或启动。

