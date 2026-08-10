# 2.3.0.21 Test Channel Defaults

Build marker: `XNP_V2_2321_TEST_INSTANT_STABLE_NORMAL_COOLDOWN_SPLIT_P`.

This Test channel keeps the same cooldown implementation, Sandbox option keys, and `0..30` game-day ranges as Stable. Its only approved gameplay-default difference is the three channel defaults:

- Purple base cooldown: `0` game days.
- Green barrage cooldown: `0` game days.
- Red use cooldown: `0` game days.

`0` means no cooldown delay. It does not enable Purple auto-rearm: Purple remains manual re-enable with the existing `0.12` threshold. This is a test channel only; real-game validation remains required.
