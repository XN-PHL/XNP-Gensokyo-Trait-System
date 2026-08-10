# XNP Gensokyo Trait System 2.3.0.20

Public release-preparation source for Project Zomboid Build 42.20.

This directory contains two independent channels:

- `TEST/`: `XNP_PZ_DistanceRunnerTrait_Test`
- `STABLE/`: `XNP_PZ_DistanceRunnerTrait`

Their gameplay files are identical. The only intended differences are channel identity in `mod.info` and `XNP_DR_Constants.lua`.

## Cooldown policy

- Purple Phoenix successful revive: 7 game days by default.
- Green independent barrage successful activation: 5 game days by default.
- Red point successful use: 2 game days per player by default.

All three canonical cooldowns use world-age game hours and persistent player modData deadlines. Sandbox options accept whole days from 0 to 30. A value of 0 disables that cooldown. Existing legacy real-time Phoenix deadline data is read only for compatibility; newly started cooldowns do not use real seconds.

## Validation boundary

The source passed offline Kahlua syntax and deterministic harness checks. It has not been started in Project Zomboid as part of this publication operation.
