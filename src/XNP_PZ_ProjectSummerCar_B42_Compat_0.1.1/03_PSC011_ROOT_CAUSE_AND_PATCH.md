# PSC 0.1.1 根因与补丁

## 根因

Project Summer Car 的 GasTank 回调需要发动机功率。B42.20.3 的 `BaseVehicle:getEnginePower()` 可从 Kahlua 调用，但 PSC 的 VirtualVehicle 路径不能调用同一方法；内部 `VehicleEngine:getPower()` 也没有暴露给当前 Kahlua。

因此，把私有 Java 对象路线改写成 Lua 调用并不可靠。安全等价路线必须在对象仍是 BaseVehicle 时读取公开的精确值。

## 实现

兼容层在真实 PSC Engine/GasTank BaseVehicle 回调中读取 `getEnginePower()`，并写入 Engine part 的专属字段：

```text
xnpPscCompat011Schema
xnpPscCompat011EnginePower
xnpPscCompat011ScriptName
xnpPscCompat011VehicleId
xnpPscCompat011Source=BASEVEHICLE_GETENGINEPOWER
```

`VirtualVehicle:set(base)` 接管同一套 parts 后，兼容层从 Engine part 读取缓存，并只给 PSC 原 GasTank 回调提供一个 `getEnginePower()` 转发能力。原油耗公式和其余方法仍由原对象处理。

Battery 和 `chargeBattery` 的缺失能力则由 Battery part `modData` 补齐。

## 保存重载

实机证据显示：重载后 schema/source 仍存在，但功率字段在 Base 回调前读为 `0`。兼容层随后通过当前 BaseVehicle 的公开 getter 重建为 `4625`，VirtualVehicle 再解析到同一 `4625`。

这说明正确语义是“重载后按真实 Base 回调重建”，而不是假设数值字段永远原样持久化。

## 安全边界

- 不调用未暴露的 `VehicleEngine:getPower()`。
- 不硬编码车辆功率。
- 不返回伪造的 `0` 或 `1`。
- 不改 Project Summer Car 文件。
- 未知对象和不可信缓存调用原回调并保留原异常。
- 缓存只使用 `xnpPscCompat011*` 命名空间。
