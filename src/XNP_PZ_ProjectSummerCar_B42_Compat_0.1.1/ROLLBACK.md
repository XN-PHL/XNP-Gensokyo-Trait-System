# 回滚

退出游戏后停用或移除 `XNP_PZ_ProjectSummerCar_B42_Compat`。

兼容层不写 GlobalModData、不改 Sandbox、不改 PSC Workshop、不复制 PSC 资源。0.1.1 会在 Engine part modData 中保存 `xnpPscCompat011*` 命名空间字段；停用后这些字段不会被读取，也不会影响 PSC 原 callback、燃油或车辆属性，因此无需清理存档。
