# Changelog

## 0.1.1

- Replaced the non-Kahlua-exposed `VehicleEngine:getPower()` route.
- Captures exact `BaseVehicle:getEnginePower()` values into namespaced Engine-part modData.
- Restores the same value after `VirtualVehicle:set(base)` transfers the original parts collection.
- Rejects missing, cross-script and cross-vehicle caches without guessing a value.
- Keeps unknown-path exceptions visible and adds focused capture/cache diagnostics.

## 0.1.0

- Added post-load VirtualVehicle capability adapter for PSC Battery.
- Added exact `VehicleEngine:getPower()` equivalent for PSC GasTank.
- Preserved normal BaseVehicle callbacks without interception changes.
- Added install-once, rate-limited diagnostics and no-persistence rollback.
