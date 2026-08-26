# 运行诊断

加载成功应出现：

```text
[XNP PSC COMPAT] BUILD_MARKER=XNP_PSC_B42_COMPAT_011_VIRTUAL_ENGINE_POWER_EQUIVALENT_A installed=true
```

BaseVehicle 首次写入精确功率缓存，以及 VirtualVehicle 首次进入 `BATTERY`、`GAS_TANK` 或 `CHARGE_BATTERY` 适配路线时会限频输出诊断。每类最多三条，不持续刷屏。

`GAS_TANK result=FAIL_CLOSED` 表示没有可信缓存、脚本不匹配或车辆 ID 不匹配。此状态不会伪造功率值，PSC 原异常会保留。

`ISTransferFluid` 警告来自 PSC 42.15 的未使用陈旧 require，本兼容层不会伪造空模块来隐藏它。
