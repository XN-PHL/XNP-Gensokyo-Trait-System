# Static Audit

```text
MOD_ID=XNP_PZ_ProjectSummerCar_B42_Compat
VERSION=0.1.1
BUILD_MARKER=XNP_PSC_B42_COMPAT_011_VIRTUAL_ENGINE_POWER_EQUIVALENT_A
TARGET=PZ_B42.20.3_PROJECT_SUMMER_CAR_1.0
```

## Scope

- One production server Lua file plus isolated offline/runtime test tooling.
- No Project Summer Car source, texture, model, sound, binary, or Workshop asset is included.
- No Sandbox option, balancing value, GlobalModData key, or permanent scheduler is added by the production mod.
- Runtime evidence was collected only in a dedicated `-nosteam` cachedir. Live mods, real saves, Workshop, and the game installation were not written.

## Capability repair

- `VirtualVehicle` Battery uses Battery part `modData` as the PSC `batteryDraw` accumulator.
- `BaseVehicle:getEnginePower()` is captured exactly during real PSC Engine/GasTank callbacks into namespaced Engine part `modData`.
- `VirtualVehicle:set(base)` receives the same parts and reads that exact captured value through a forwarding proxy.
- Save/reload may retain schema/source while resetting the cached numeric field. A real BaseVehicle callback then rebuilds the current exact value before Virtual conversion.
- Missing, stale, cross-script, or cross-vehicle cache data is fail-closed. No hardcoded power, fake 0/1 value, or swallowed unknown exception is used.
- Installation is idempotent and each diagnostic category is capped at three messages.

## Verified gates

```text
KAHLUA_SYNTAX_TOTAL=6
KAHLUA_SYNTAX_FAILED=0
OFFLINE_HARNESS=PSC011_OFFLINE_HARNESS_PASS
STATIC_SCAN_RESULT=PASS
SOURCE_FILE_COUNT=33
LUA_TOTAL_LINES=1744
POWERSHELL_PARSE_ERROR_COUNT=0
EMPTY_FILE_COUNT=0
UTF8_BOM_FILE_COUNT=0
NULL_BYTE_FILE_COUNT=0
THIRD_PARTY_ASSET_FILE_COUNT=0
NORMAL_BASEVEHICLE_CALLBACK_PASSTHROUGH=PASS
VIRTUAL_BATTERY_PART_MODDATA_ADAPTER=PASS
VIRTUAL_GASTANK_EXACT_POWER_ADAPTER=PASS
DIRECT_CHARGE_ADAPTER=PASS
INSTALL_IDEMPOTENCE=PASS
UNKNOWN_EXCEPTION_SWALLOW_COUNT=0
TWO_PROCESS_RUNTIME=PASS
SAVE_RELOAD=PASS
VIRTUAL_SAVE_RESTORE=PASS
VEHICLE_UPDATE_CONTINUES=PASS
RUNTIME_CLEANUP=PASS
```

Final text scans and packaging checks are recorded in `FINAL_REPORT.md` and `MANIFEST_SHA256.txt`.

## Remaining boundary

```text
MULTIPLAYER_NOT_YET_VALIDATED
LONG_DRIVE_STRESS_NOT_RUN_IN_THIS_PHASE
FULL_437_MATRIX_NOT_STARTED_BY_USER_INSTRUCTION
```
