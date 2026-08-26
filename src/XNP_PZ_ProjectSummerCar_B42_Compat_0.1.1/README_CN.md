# XNP Project Summer Car B42.20 Compat 0.1.1

这是 Project Summer Car 的独立后置兼容层，不包含第三方源码或资源。

它只修复 B42.20.3 `VirtualVehicle` 执行 PSC 车辆部件回调时缺少的两个能力：

- Battery：`VirtualVehicle` 没有 `getModData()`，改用 Battery part 的 `getModData()` 作为同一轮 batteryDraw 累加器。
- GasTank：`VehicleEngine:getPower()` 虽在 Java 中存在，但 `VehicleEngine` userdata 未向当前 Kahlua 暴露。0.1.1 在车辆仍为 `BaseVehicle` 时通过已暴露的 `getEnginePower()` 精确捕获当前值，并写入 Engine part 的兼容层专属 modData；`VirtualVehicle:set(base)` 接管同一套 parts 后读取该值。

正常 `BaseVehicle` 仍调用 PSC 原函数，兼容层只在调用前后刷新精确功率缓存。存档重载后若 Engine part 的功率字段未恢复，下一次真实 BaseVehicle Engine/GasTank 回调会用当前 `getEnginePower()` 重建缓存；随后转换出的 `VirtualVehicle` 才使用该精确值。缓存缺失、脚本不匹配或车辆 ID 不匹配时不猜值、不返回 0/1，仍调用原函数并保留原异常。

0.1.1 不修改 Project Summer Car、不改变油耗公式，也不包含第三方源码或资源。两进程隔离实机夹具已通过，边界与数值见 `05_PSC011_TEST.md`。
