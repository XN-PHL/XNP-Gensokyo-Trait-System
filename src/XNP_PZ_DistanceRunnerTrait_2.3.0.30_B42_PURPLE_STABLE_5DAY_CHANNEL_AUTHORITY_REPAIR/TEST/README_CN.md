# XNP 幻想乡特质系统 V2 2.3.0.30 Test

这是 Project Zomboid Build 42.20 的独立测试 SOURCE，用于修复紫色技能在 Test/Stable 之间串用冷却计时单位的问题。

- Mod ID：`XNP_PZ_DistanceRunnerTrait_Test`
- 通道：`B42_20_TEST_LOCAL`
- 紫色冷却权威：真实会话秒
- 默认冷却：5 秒
- Build marker：`XNP_V2_2330_PURPLE_STABLE_5DAY_CHANNEL_AUTHORITY_REPAIR_Z`
- 实机状态：`NOT_TESTED`

每次恢复提交都会重新解析当前通道的只读快照。测试版不会接受 Stable 的游戏日模式；发现异通道活动状态时会先备份，再按当前通道重建。残机、10 秒无敌、致命跌落链和其他颜色技能不在本轮改动范围。

Test 与 Stable 只能启用一个。本 SOURCE 未被 Codex 安装或启动。

